#!/bin/bash
set -euo pipefail

# social-formatter.sh - Batch format videos for social media
# Creates 16:9, 9:16, and 1:1 aspect ratio variants with logo overlay

VERSION="1.0.0"
OUTPUT_DIR="./output"
DEFAULT_CRF=20
DEFAULT_PRESET="veryfast"
DEFAULT_MARGIN=40

# Color codes for logging
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Global variables
INPUT_PATH=""
LOGO_PATH=""
CRF=$DEFAULT_CRF
PRESET=$DEFAULT_PRESET
MAXRATE=""
BUFSIZE=""
PARALLEL_MODE=false
FORCE_MODE=false
VERBOSE_MODE=false

# Counters for summary
TOTAL_FILES=0
SUCCESS_COUNT=0
FAILURE_COUNT=0
declare -A FAILURES

usage() {
    cat << EOF
social-formatter.sh v$VERSION - Batch format videos for social media

USAGE:
    $0 -i INPUT -l LOGO [OPTIONS]

REQUIRED:
    -i, --input PATH        Input video file or directory
    -l, --logo PATH         Logo PNG file (with alpha channel)

OPTIONS:
    --crf VALUE            Video quality (default: $DEFAULT_CRF)
    --preset VALUE         FFmpeg preset (default: $DEFAULT_PRESET)
    --maxrate VALUE        Max bitrate (e.g., 5M) - enables constrained VBR
    --bufsize VALUE        Buffer size (e.g., 10M) - used with maxrate
    --parallel             Use GNU parallel if available
    --force                Overwrite existing output files
    --verbose              Enable verbose FFmpeg logging
    -h, --help             Show this help

EXAMPLES:
    # Single file
    $0 -i video.mp4 -l logo.png

    # Directory with parallel processing
    $0 -i ./videos -l ./brand/logo.png --parallel

    # Custom quality and bitrate cap
    $0 -i video.mp4 -l logo.png --crf 22 --preset fast --maxrate 6M --bufsize 12M

OUTPUT:
    Creates ./output/ with three variants per input:
    - <basename>__169.mp4 (1920x1080)
    - <basename>__916.mp4 (1080x1920) 
    - <basename>__11.mp4  (1080x1080)

REQUIREMENTS:
    - FFmpeg (required)
    - GNU parallel (optional, for --parallel)
    - Logo must be PNG with alpha channel

EOF
}

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1" >&2
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1" >&2
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1" >&2
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1" >&2
}

check_dependencies() {
    if ! command -v ffmpeg >/dev/null 2>&1; then
        log_error "FFmpeg not found. Please install FFmpeg first."
        exit 1
    fi

    if $PARALLEL_MODE && ! command -v parallel >/dev/null 2>&1; then
        log_warn "GNU parallel not found. Falling back to serial processing."
        PARALLEL_MODE=false
    fi
}

validate_logo() {
    if [[ ! -f "$LOGO_PATH" ]]; then
        log_error "Logo file not found: $LOGO_PATH"
        exit 1
    fi

    if [[ ! "$LOGO_PATH" =~ \.(png|PNG)$ ]]; then
        log_error "Logo must be a PNG file: $LOGO_PATH"
        exit 1
    fi

    # Check if PNG has alpha channel using ffprobe
    if ! ffprobe -v quiet -select_streams v:0 -show_entries stream=pix_fmt -of csv=p=0 "$LOGO_PATH" 2>/dev/null | grep -q "rgba\|ya8\|yuva"; then
        log_warn "Logo may not have alpha channel. Results may vary."
    fi
}

get_video_files() {
    local input_path="$1"
    local files=()

    if [[ -f "$input_path" ]]; then
        files=("$input_path")
    elif [[ -d "$input_path" ]]; then
        while IFS= read -r -d '' file; do
            files+=("$file")
        done < <(find "$input_path" -maxdepth 1 -type f \( -iname "*.mp4" -o -iname "*.mov" -o -iname "*.mkv" -o -iname "*.avi" -o -iname "*.m4v" \) -print0 | sort -z)
    else
        log_error "Input path not found or invalid: $input_path"
        exit 1
    fi

    if [[ ${#files[@]} -eq 0 ]]; then
        log_error "No video files found in: $input_path"
        exit 1
    fi

    printf '%s\n' "${files[@]}"
}

build_ffmpeg_command() {
    local input_file="$1"
    local output_file="$2" 
    local width="$3"
    local height="$4"
    
    local filter_complex="[0:v]scale=${width}:${height}:force_original_aspect_ratio=increase,crop=${width}:${height}[v];[1]scale='if(gt(iw,${width}*0.25),${width}*0.25,iw)':'-1'[logo];[v][logo]overlay=(${width}-w)/2:${height}-h-${DEFAULT_MARGIN}:format=auto"
    
    local rate_control=""
    if [[ -n "$MAXRATE" && -n "$BUFSIZE" ]]; then
        rate_control="-maxrate $MAXRATE -bufsize $BUFSIZE"
    fi

    local verbose_flag=""
    if $VERBOSE_MODE; then
        verbose_flag="-v verbose"
    else
        verbose_flag="-v warning"
    fi

    echo "ffmpeg -y $verbose_flag -i \"$input_file\" -i \"$LOGO_PATH\" -filter_complex \"$filter_complex\" -map 0:v:0 -map 0:a? -c:v libx264 -pix_fmt yuv420p -profile:v high -preset $PRESET -crf $CRF $rate_control -c:a aac -b:a 128k -ac 2 -movflags +faststart -t 30 \"$output_file\""
}

process_single_video() {
    local input_file="$1"
    local basename=$(basename "$input_file")
    local filename="${basename%.*}"
    local success_variants=0
    local failed_variants=()

    log_info "Processing: $basename"

    # Create variants
    local variants=(
        "${filename}__169.mp4:1920:1080"
        "${filename}__916.mp4:1080:1920"
        "${filename}__11.mp4:1080:1080"
    )

    for variant in "${variants[@]}"; do
        IFS=':' read -r output_name width height <<< "$variant"
        local output_file="$OUTPUT_DIR/$output_name"

        # Skip if exists and not forcing
        if [[ -f "$output_file" ]] && ! $FORCE_MODE; then
            log_warn "Skipping existing file: $output_name"
            ((success_variants++))
            continue
        fi

        log_info "Creating ${width}x${height} variant: $output_name"

        local cmd=$(build_ffmpeg_command "$input_file" "$output_file" "$width" "$height")
        
        if eval "$cmd" 2>/dev/null; then
            local size=$(du -h "$output_file" | cut -f1)
            local duration=$(ffprobe -v quiet -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$output_file" 2>/dev/null | cut -d. -f1 || echo "?")
            log_success "Created $output_name (${size}, ${duration}s)"
            ((success_variants++))
        else
            log_error "Failed to create $output_name"
            failed_variants+=("$output_name")
        fi
    done

    if [[ $success_variants -eq 3 ]]; then
        ((SUCCESS_COUNT++))
        return 0
    else
        ((FAILURE_COUNT++))
        FAILURES["$basename"]="${failed_variants[*]}"
        return 1
    fi
}

export -f process_single_video build_ffmpeg_command log_info log_warn log_error log_success
export OUTPUT_DIR LOGO_PATH CRF PRESET MAXRATE BUFSIZE FORCE_MODE VERBOSE_MODE DEFAULT_MARGIN
export RED GREEN YELLOW BLUE NC

process_videos() {
    local files=("$@")
    TOTAL_FILES=${#files[@]}

    log_info "Processing $TOTAL_FILES video file(s)..."

    if $PARALLEL_MODE && [[ $TOTAL_FILES -gt 1 ]]; then
        local cores=$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)
        local jobs=$((cores > 1 ? cores - 1 : 1))
        log_info "Using parallel processing with $jobs jobs"
        
        printf '%s\n' "${files[@]}" | parallel -j"$jobs" process_single_video
    else
        for file in "${files[@]}"; do
            process_single_video "$file"
        done
    fi
}

print_summary() {
    echo
    echo "==================== SUMMARY ===================="
    echo "Total files processed: $TOTAL_FILES"
    echo "Successful: $SUCCESS_COUNT"
    echo "Failed: $FAILURE_COUNT"

    if [[ $FAILURE_COUNT -gt 0 ]]; then
        echo
        echo "Failures:"
        for file in "${!FAILURES[@]}"; do
            echo "  $file: ${FAILURES[$file]}"
        done
    fi

    if [[ $SUCCESS_COUNT -gt 0 ]]; then
        echo
        echo "Output files created in: $OUTPUT_DIR"
    fi
    echo "=================================================="
}

parse_arguments() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -i|--input)
                INPUT_PATH="$2"
                shift 2
                ;;
            -l|--logo)
                LOGO_PATH="$2"
                shift 2
                ;;
            --crf)
                CRF="$2"
                shift 2
                ;;
            --preset)
                PRESET="$2"
                shift 2
                ;;
            --maxrate)
                MAXRATE="$2"
                shift 2
                ;;
            --bufsize)
                BUFSIZE="$2"
                shift 2
                ;;
            --parallel)
                PARALLEL_MODE=true
                shift
                ;;
            --force)
                FORCE_MODE=true
                shift
                ;;
            --verbose)
                VERBOSE_MODE=true
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                log_error "Unknown option: $1"
                usage
                exit 1
                ;;
        esac
    done

    # Validate required arguments
    if [[ -z "$INPUT_PATH" ]]; then
        log_error "Input path is required (-i/--input)"
        usage
        exit 1
    fi

    if [[ -z "$LOGO_PATH" ]]; then
        log_error "Logo path is required (-l/--logo)" 
        usage
        exit 1
    fi

    # Validate maxrate/bufsize pair
    if [[ -n "$MAXRATE" && -z "$BUFSIZE" ]] || [[ -z "$MAXRATE" && -n "$BUFSIZE" ]]; then
        log_error "Both --maxrate and --bufsize must be specified together"
        exit 1
    fi
}

main() {
    parse_arguments "$@"
    check_dependencies
    validate_logo

    # Create output directory
    mkdir -p "$OUTPUT_DIR"

    # Get list of video files
    readarray -t video_files < <(get_video_files "$INPUT_PATH")

    # Process videos
    process_videos "${video_files[@]}"

    # Print summary
    print_summary

    # Exit with appropriate code
    if [[ $SUCCESS_COUNT -eq 0 ]]; then
        exit 1
    else
        exit 0
    fi
}

# Run main function if script is executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
# social-formatter

A production-ready command-line tool that batch-formats videos for social media platforms. Creates three aspect ratio variants (16:9, 9:16, 1:1) with logo overlay, optimized for social media requirements.

## Features

- **Multiple aspect ratios**: Generates 16:9 (1920x1080), 9:16 (1080x1920), and 1:1 (1080x1080) variants
- **Logo overlay**: Bottom-center logo placement with automatic scaling and safe margins
- **Duration capping**: Automatically limits output to 30 seconds maximum
- **Batch processing**: Handle single files or entire directories
- **Parallel processing**: Optional GNU parallel support for faster processing
- **Quality control**: Configurable CRF, presets, and bitrate capping
- **Robust error handling**: Continues processing on failures, provides detailed summaries

## Requirements

- **FFmpeg** (required) - Video processing engine
- **GNU parallel** (optional) - For parallel processing with `--parallel` flag

### Installation

```bash
# Make the script executable
chmod +x social-formatter.sh

# Optionally, add to PATH for system-wide access
sudo cp social-formatter.sh /usr/local/bin/social-formatter
```

## Usage

### Basic Usage

```bash
# Process a single video
./social-formatter.sh -i video.mp4 -l logo.png

# Process all videos in a directory
./social-formatter.sh -i ./videos -l ./brand/logo.png
```

### Advanced Options

```bash
# Use parallel processing with custom quality settings
./social-formatter.sh -i ./videos -l logo.png --parallel --crf 22 --preset fast

# Apply bitrate capping for platform requirements
./social-formatter.sh -i video.mp4 -l logo.png --maxrate 5M --bufsize 10M

# Force overwrite existing outputs
./social-formatter.sh -i ./videos -l logo.png --force

# Enable verbose FFmpeg logging for debugging
./social-formatter.sh -i video.mp4 -l logo.png --verbose
```

### Command Line Options

| Option | Description | Default |
|--------|-------------|---------|
| `-i, --input PATH` | Input video file or directory | Required |
| `-l, --logo PATH` | Logo PNG file (with alpha) | Required |
| `--crf VALUE` | Video quality (0-51, lower = better) | 20 |
| `--preset VALUE` | FFmpeg preset (ultrafast, superfast, veryfast, faster, fast, medium, slow, slower, veryslow) | veryfast |
| `--maxrate VALUE` | Max bitrate (e.g., 5M) for constrained VBR | None |
| `--bufsize VALUE` | Buffer size (e.g., 10M) used with maxrate | None |
| `--parallel` | Use GNU parallel if available | false |
| `--force` | Overwrite existing output files | false |
| `--verbose` | Enable verbose FFmpeg logging | false |

## Output

The tool creates an `./output` directory with three variants per input video:

- `<basename>__169.mp4` - 1920x1080 (16:9 landscape)
- `<basename>__916.mp4` - 1080x1920 (9:16 portrait/stories)  
- `<basename>__11.mp4` - 1080x1080 (1:1 square)

### Example Output Structure

```
./output/
├── myvideo__169.mp4
├── myvideo__916.mp4
├── myvideo__11.mp4
├── anothervideo__169.mp4
├── anothervideo__916.mp4
└── anothervideo__11.mp4
```

## Technical Details

### Video Processing

- **Aspect handling**: Scale to cover and center crop for exact dimensions
- **Logo scaling**: Automatically scales logos larger than 25% of video width
- **Logo placement**: Bottom-center with 40px margin from bottom edge
- **Duration**: Capped at 30 seconds (preserves shorter videos)

### Encoding Settings

- **Video codec**: H.264 (libx264) with high profile
- **Pixel format**: YUV420P for maximum compatibility
- **Audio codec**: AAC, 128kbps, stereo
- **Container**: MP4 with fast-start for web streaming
- **Metadata**: Preserves title/artist when present

### Filter Chain

The tool uses sophisticated FFmpeg filter chains for each aspect ratio:

```bash
# Example for 1920x1080 variant
[0:v]scale=1920:1080:force_original_aspect_ratio=increase,crop=1920:1080[v];
[1]scale='if(gt(iw,1920*0.25),1920*0.25,iw)':'-1'[logo];
[v][logo]overlay=(1920-w)/2:1080-h-40:format=auto
```

### Quality Controls

- **CRF (Constant Rate Factor)**: Default 20 provides good quality/size balance
  - Lower values (18-23) = higher quality, larger files
  - Higher values (24-28) = lower quality, smaller files
- **Presets**: Control encoding speed vs efficiency
  - `veryfast`: Default, good balance
  - `fast/medium`: Better compression, slower encoding
  - `slow/slower`: Best compression, much slower
- **Bitrate capping**: Use `--maxrate` and `--bufsize` together for platform limits

## Supported Formats

### Input Formats
- MP4 (.mp4)
- MOV (.mov) 
- MKV (.mkv)
- AVI (.avi)
- M4V (.m4v)

### Logo Requirements
- PNG format with alpha channel
- Transparent background recommended
- Will be automatically scaled if larger than 25% of video width

## Limitations

- **Simple cropping**: Uses center crop only, no intelligent reframing
- **No subtitle handling**: Text overlays not supported beyond logo
- **Audio sync**: Preserves original audio, may not match trimmed video perfectly
- **Metadata**: Limited metadata preservation

## Troubleshooting

### Common Issues

**FFmpeg not found**
```bash
# macOS with Homebrew
brew install ffmpeg

# Ubuntu/Debian
sudo apt update && sudo apt install ffmpeg

# CentOS/RHEL
sudo yum install epel-release && sudo yum install ffmpeg
```

**Logo validation fails**
- Ensure logo is PNG format
- Check that file path is correct
- Verify PNG has alpha channel (transparency)

**Parallel processing not working**
- Install GNU parallel: `brew install parallel` (macOS) or `sudo apt install parallel` (Ubuntu)
- Or remove `--parallel` flag to use serial processing

**Output quality issues**
- Try lower CRF values (18-22) for better quality
- Use slower presets (`slow`, `slower`) for better compression
- Adjust `--maxrate` and `--bufsize` for platform requirements

### Verbose Logging

Use `--verbose` flag to see detailed FFmpeg output for debugging:

```bash
./social-formatter.sh -i video.mp4 -l logo.png --verbose
```

### Platform-Specific Bitrate Limits

Common social media platform limits:

```bash
# Instagram (recommended)
--maxrate 5M --bufsize 10M

# TikTok (recommended) 
--maxrate 6M --bufsize 12M

# Twitter (required)
--maxrate 25M --bufsize 50M
```

## Exit Codes

- **0**: Success (at least one file processed successfully)
- **1**: Total failure (no files processed successfully, or fatal error)

The tool will continue processing remaining files even if some fail, and provide a detailed summary at the end.
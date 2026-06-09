# PX4 Docker 编译辅助脚本
# 用法: .\build.ps1 [build|image|run|shell]

param(
    [Parameter(Position=0)]
    [ValidateSet("build", "image", "run", "shell")]
    [string]$Action = "build"
)

switch ($Action) {
    "build" {
        Write-Host "Building PX4 Docker image (from Dockerfile)..." -ForegroundColor Green
        docker compose build
    }
    "image" {
        Write-Host "========================================" -ForegroundColor Cyan
        Write-Host "  Step 1: Build image with cache layers" -ForegroundColor Cyan
        Write-Host "========================================" -ForegroundColor Cyan
        docker compose build

        Write-Host ""
        Write-Host "========================================" -ForegroundColor Cyan
        Write-Host "  Step 2: Tag image for reuse" -ForegroundColor Cyan
        Write-Host "========================================" -ForegroundColor Cyan
        docker tag px4-dev:ubuntu22.04 px4-toolchain:v1.14.0
        Write-Host "Image tagged as px4-toolchain:v1.14.0" -ForegroundColor Green

        Write-Host ""
        Write-Host "========================================" -ForegroundColor Cyan
        Write-Host "  Build complete! Next steps:" -ForegroundColor Cyan
        Write-Host "========================================" -ForegroundColor Cyan
        Write-Host "  1. Edit docker-compose.yml:" -ForegroundColor Yellow
        Write-Host "     - Comment out the 'build:' section" -ForegroundColor White
        Write-Host "     - Uncomment 'image: px4-toolchain:v1.14.0'" -ForegroundColor White
        Write-Host "  2. (Optional) Push to registry:" -ForegroundColor Yellow
        Write-Host "     docker tag px4-toolchain:v1.14.0 <registry>/px4-toolchain:v1.14.0" -ForegroundColor White
        Write-Host "     docker push <registry>/px4-toolchain:v1.14.0" -ForegroundColor White
        Write-Host "  3. Use '.\build.ps1 run' to start instantly" -ForegroundColor White
    }
    "run" {
        Write-Host "Starting PX4 dev container..." -ForegroundColor Green
        docker compose run --rm px4-dev
    }
    "shell" {
        Write-Host "Connecting to running px4-dev container..." -ForegroundColor Green
        docker exec -it px4-dev bash
    }
}

# Makefile for passthrough-auth-server cross-compilation

# Binary name
BINARY_NAME = passthrough-auth-server

# Version - can be overridden with make VERSION=x.x.x
VERSION ?= latest

# Build directory
BUILD_DIR = dist

# Go build flags
LDFLAGS = -ldflags "-s -w"
GO_BUILD = CGO_ENABLED=0 go build $(LDFLAGS)

# Target platforms
PLATFORMS = \
	linux/amd64 \
	linux/arm64 \
	darwin/amd64 \
	darwin/arm64

# Default target
.PHONY: all
all: clean build-all

# Create build directory
$(BUILD_DIR)/:
	mkdir -p $(BUILD_DIR)

# Build for all platforms
.PHONY: build-all
build-all: $(BUILD_DIR)/
	@echo "Building $(BINARY_NAME) for all platforms..."
	@for platform in $(PLATFORMS); do \
		GOOS=$$(echo $$platform | cut -d'/' -f1); \
		GOARCH=$$(echo $$platform | cut -d'/' -f2); \
		output_name=$(BUILD_DIR)/$(BINARY_NAME)-$$GOOS-$$GOARCH; \
		if [ $$GOOS = "windows" ]; then output_name=$${output_name}.exe; fi; \
		echo "Building for $$GOOS/$$GOARCH..."; \
		GOOS=$$GOOS GOARCH=$$GOARCH $(GO_BUILD) -o $$output_name .; \
		if [ $$? -eq 0 ]; then \
			echo "✓ Built $$output_name"; \
		else \
			echo "✗ Failed to build for $$GOOS/$$GOARCH"; \
			exit 1; \
		fi; \
	done
	@echo "All builds completed successfully!"

# Individual platform targets
.PHONY: linux-amd64
linux-amd64: $(BUILD_DIR)/
	@echo "Building for Linux AMD64..."
	GOOS=linux GOARCH=amd64 $(GO_BUILD) -o $(BUILD_DIR)/$(BINARY_NAME)-linux-amd64 .

.PHONY: linux-arm64
linux-arm64: $(BUILD_DIR)/
	@echo "Building for Linux ARM64..."
	GOOS=linux GOARCH=arm64 $(GO_BUILD) -o $(BUILD_DIR)/$(BINARY_NAME)-linux-arm64 .

.PHONY: darwin-amd64
darwin-amd64: $(BUILD_DIR)/
	@echo "Building for macOS AMD64..."
	GOOS=darwin GOARCH=amd64 $(GO_BUILD) -o $(BUILD_DIR)/$(BINARY_NAME)-darwin-amd64 .

.PHONY: darwin-arm64
darwin-arm64: $(BUILD_DIR)/
	@echo "Building for macOS ARM64..."
	GOOS=darwin GOARCH=arm64 $(GO_BUILD) -o $(BUILD_DIR)/$(BINARY_NAME)-darwin-arm64 .

# Build for current platform
.PHONY: build
build: $(BUILD_DIR)/
	@echo "Building for current platform..."
	$(GO_BUILD) -o $(BUILD_DIR)/$(BINARY_NAME) .

# Development build (faster, with debug info)
.PHONY: dev
dev: $(BUILD_DIR)/
	@echo "Building development version..."
	CGO_ENABLED=0 go build -o $(BUILD_DIR)/$(BINARY_NAME) .

# Format code
.PHONY: fmt
fmt:
	go fmt ./...

# Lint code (requires golangci-lint)
.PHONY: lint
lint:
	golangci-lint run

# Tidy dependencies
.PHONY: tidy
tidy:
	go mod tidy

# Vendor dependencies
.PHONY: vendor
vendor:
	go mod vendor

# Clean build artifacts
.PHONY: clean
clean:
	rm -rf $(BUILD_DIR)

# Install dependencies
.PHONY: deps
deps:
	go mod download

# Create release archives
.PHONY: release
release: build-all
	@echo "Creating release archives..."
	@cd $(BUILD_DIR) && \
	for binary in $(BINARY_NAME)-*; do \
		if [ -f "$$binary" ]; then \
			echo "Creating archive for $$binary"; \
			tar -czf "$$binary.tar.gz" "$$binary"; \
			echo "✓ Created $$binary.tar.gz"; \
		fi; \
	done
	@echo "Release archives created!"

# Show build info
.PHONY: info
info:
	@echo "Binary name: $(BINARY_NAME)"
	@echo "Version: $(VERSION)"
	@echo "Build directory: $(BUILD_DIR)"
	@echo "Target platforms:"
	@for platform in $(PLATFORMS); do \
		echo "  - $$platform"; \
	done

# Docker registry and image settings
DOCKER_REGISTRY ?= 
DOCKER_IMAGE = $(DOCKER_REGISTRY)$(BINARY_NAME)
DOCKER_PLATFORMS = linux/amd64,linux/arm64

# Docker build for current platform
.PHONY: docker
docker:
	@echo "Building Docker image for current platform..."
	docker build -t $(DOCKER_IMAGE):$(VERSION) -t $(DOCKER_IMAGE):latest .
	@echo "✓ Docker image built: $(DOCKER_IMAGE):$(VERSION)"

# Docker build for multiple architectures (requires buildx)
.PHONY: docker-buildx
docker-buildx:
	@echo "Building multi-architecture Docker image..."
	@if ! docker buildx version >/dev/null 2>&1; then \
		echo "Error: docker buildx is required for multi-architecture builds"; \
		echo "Please install Docker Buildx or use 'make docker' for single architecture"; \
		exit 1; \
	fi
	docker buildx create --name $(BINARY_NAME)-builder --use --bootstrap 2>/dev/null || true
	docker buildx build \
		--platform $(DOCKER_PLATFORMS) \
		--tag $(DOCKER_IMAGE):$(VERSION) \
		--tag $(DOCKER_IMAGE):latest \
		--push \
		.
	@echo "✓ Multi-architecture Docker image built and pushed: $(DOCKER_IMAGE):$(VERSION)"

# Docker build and load for multiple architectures (no push)
.PHONY: docker-buildx-load
docker-buildx-load:
	@echo "Building multi-architecture Docker image (load locally)..."
	@if ! docker buildx version >/dev/null 2>&1; then \
		echo "Error: docker buildx is required for multi-architecture builds"; \
		exit 1; \
	fi
	docker buildx create --name $(BINARY_NAME)-builder --use --bootstrap 2>/dev/null || true
	docker buildx build \
		--platform $(DOCKER_PLATFORMS) \
		--tag $(DOCKER_IMAGE):$(VERSION) \
		--tag $(DOCKER_IMAGE):latest \
		--load \
		.
	@echo "✓ Multi-architecture Docker image built and loaded locally: $(DOCKER_IMAGE):$(VERSION)"

# Docker push
.PHONY: docker-push
docker-push:
	@echo "Pushing Docker image..."
	docker push $(DOCKER_IMAGE):$(VERSION)
	docker push $(DOCKER_IMAGE):latest
	@echo "✓ Docker image pushed: $(DOCKER_IMAGE):$(VERSION)"

# Clean Docker artifacts
.PHONY: docker-clean
docker-clean:
	@echo "Cleaning Docker artifacts..."
	-docker rmi $(DOCKER_IMAGE):$(VERSION) 2>/dev/null || true
	-docker rmi $(DOCKER_IMAGE):latest 2>/dev/null || true
	-docker buildx rm $(BINARY_NAME)-builder 2>/dev/null || true
	@echo "✓ Docker artifacts cleaned"

# Docker development build (faster, with cache)
.PHONY: docker-dev
docker-dev:
	@echo "Building Docker image for development..."
	docker build --target builder -t $(DOCKER_IMAGE):dev-builder .
	docker build -t $(DOCKER_IMAGE):dev .
	@echo "✓ Development Docker image built: $(DOCKER_IMAGE):dev"

# Help
.PHONY: help
help:
	@echo "Available targets:"
	@echo "  all          - Clean and build for all platforms"
	@echo "  build-all    - Build for all platforms"
	@echo "  build        - Build for current platform"
	@echo "  dev          - Development build (faster)"
	@echo "  linux-amd64  - Build for Linux AMD64"
	@echo "  linux-arm64  - Build for Linux ARM64"
	@echo "  darwin-amd64 - Build for macOS AMD64"
	@echo "  darwin-arm64 - Build for macOS ARM64"
	@echo "  fmt          - Format code"
	@echo "  lint         - Lint code (requires golangci-lint)"
	@echo "  tidy         - Tidy dependencies"
	@echo "  vendor       - Vendor dependencies"
	@echo "  clean        - Clean build artifacts"
	@echo "  deps         - Install dependencies"
	@echo "  release      - Create release archives"
	@echo "  docker       - Build Docker image for current platform"
	@echo "  docker-buildx- Build multi-arch Docker image and push"
	@echo "  docker-buildx-load - Build multi-arch Docker image locally"
	@echo "  docker-push  - Push Docker image to registry"
	@echo "  docker-clean - Clean Docker artifacts"
	@echo "  docker-dev   - Build development Docker image"
	@echo "  info         - Show build information"
	@echo "  help         - Show this help"
	@echo ""
	@echo "Variables:"
	@echo "  VERSION      - Override version (default: 'latest')"
	@echo "  DOCKER_REGISTRY - Docker registry prefix (default: empty)"
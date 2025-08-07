# --------------------------------------------------------------
# build stage
# --------------------------------------------------------------
FROM --platform=$BUILDPLATFORM golang:alpine AS builder

ARG TARGETOS
ARG TARGETARCH

WORKDIR /app
COPY . .
RUN CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH \
  go build -a --ldflags '-extldflags "-static"' -tags "netgo" \
    -installsuffix netgo -o app-server .

# --------------------------------------------------------------
# run stage
# --------------------------------------------------------------
FROM --platform=$BUILDPLATFORM alpine

COPY --from=builder /app/app-server /app/server
CMD ["/app/server"]
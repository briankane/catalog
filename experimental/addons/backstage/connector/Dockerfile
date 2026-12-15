FROM --platform=${BUILDPLATFORM:-linux/amd64} golang:1.27.1-alpine AS builder

WORKDIR /workspace
COPY go.mod go.sum ./

ARG GOPROXY
ENV GOPROXY=${GOPROXY:-https://proxy.golang.org,direct}
RUN go mod download

COPY *.go ./

ARG TARGETARCH
RUN CGO_ENABLED=0 GOOS=linux GOARCH=${TARGETARCH} go build -trimpath -ldflags="-s -w" -o manager .

FROM gcr.io/distroless/static:nonroot

COPY --from=builder /workspace/manager /usr/local/bin/manager
USER 65532:65532
EXPOSE 8080

ENTRYPOINT ["/usr/local/bin/manager"]

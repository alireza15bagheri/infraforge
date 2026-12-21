# Basic Step 1.5 build. Step 2.1 replaces the base tags with digest pins and
# the Alpine runtime with a distroless, shell-free image.
FROM golang:1.27.5 AS build

WORKDIR /src

COPY go.mod go.sum ./
RUN go mod download

COPY . .

ARG VERSION=0.1.0
ARG COMMIT=unknown
ARG BUILD_DATE=unknown

RUN CGO_ENABLED=0 GOOS=linux go build \
    -trimpath \
    -ldflags "-s -w -X main.version=${VERSION} -X main.commit=${COMMIT} -X main.buildDate=${BUILD_DATE}" \
    -o /out/forge-api ./cmd/server

FROM alpine:3.23

COPY --from=build /out/forge-api /usr/local/bin/forge-api

USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/forge-api"]

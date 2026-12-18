# 单文件二进制。运行镜像只需要 CA 证书与时区数据。
FROM golang:1.23-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/njshare .

FROM alpine:3.20
RUN apk add --no-cache ca-certificates tzdata \
    && adduser -D -u 10001 njshare \
    && mkdir -p /data \
    && chown njshare:njshare /data
COPY --from=build /out/njshare /usr/local/bin/njshare
USER njshare
EXPOSE 8080
ENV DATA_DIR=/data ADDR=:8080
ENTRYPOINT ["njshare"]

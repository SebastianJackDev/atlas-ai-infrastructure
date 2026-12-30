FROM golang:1.23-alpine AS build
WORKDIR /src
COPY go.mod ./
RUN go mod tidy && go mod download
COPY . .
RUN CGO_ENABLED=0 go build -o /out/atlas-worker ./cmd/worker

FROM alpine:3.21
RUN adduser -D -u 10001 atlas
USER atlas
COPY --from=build /out/atlas-worker /usr/local/bin/atlas-worker
ENTRYPOINT ["/usr/local/bin/atlas-worker"]

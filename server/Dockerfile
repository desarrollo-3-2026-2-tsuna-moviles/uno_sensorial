FROM --platform=$BUILDPLATFORM golang:1.23-alpine AS build
ARG TARGETARCH
WORKDIR /src
COPY go.mod ./
RUN go mod download || true
COPY . .
RUN go mod tidy && CGO_ENABLED=0 GOOS=linux GOARCH=${TARGETARCH} go build -ldflags="-s -w" -o /uno-server .

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /uno-server /uno-server
EXPOSE 8080
USER nonroot:nonroot
ENTRYPOINT ["/uno-server"]

module github.com/emergingrobotics/gorai

go 1.26.0

require (
	github.com/blackjack/webcam v0.6.1
	github.com/coder/websocket v1.8.15
	github.com/go-chi/chi/v5 v5.1.0
	github.com/google/uuid v1.6.0
	github.com/nats-io/nats-server/v2 v2.14.4
	github.com/nats-io/nats.go v1.52.0
	github.com/spf13/cobra v1.10.2
	github.com/stretchr/testify v1.11.1
	github.com/warthog618/go-gpiocdev v0.9.1
	go.bug.st/serial v1.6.4
	golang.org/x/sys v0.48.0
	google.golang.org/protobuf v1.36.11
)

// gorai-gps is required only when building with the gorai_gps build tag.
// For local development: go build -tags gorai_gps
// and add to go.mod: require github.com/emergingrobotics/gorai-gps v0.1.0
// replace github.com/emergingrobotics/gorai-gps => ../gorai-gps

require (
	github.com/antithesishq/antithesis-sdk-go v0.7.2-default-no-op // indirect
	github.com/creack/goselect v0.1.2 // indirect
	github.com/davecgh/go-spew v1.1.1 // indirect
	github.com/google/go-tpm v0.9.8 // indirect
	github.com/inconshreveable/mousetrap v1.1.0 // indirect
	github.com/klauspost/compress v1.19.0 // indirect
	github.com/minio/highwayhash v1.0.4 // indirect
	github.com/nats-io/jwt/v2 v2.8.2 // indirect
	github.com/nats-io/nkeys v0.4.16 // indirect
	github.com/nats-io/nuid v1.0.1 // indirect
	github.com/pmezard/go-difflib v1.0.0 // indirect
	github.com/spf13/pflag v1.0.9 // indirect
	golang.org/x/crypto v0.54.0 // indirect
	golang.org/x/time v0.15.0 // indirect
	gopkg.in/check.v1 v1.0.0-20201130134442-10cb98267c6c // indirect
	gopkg.in/yaml.v3 v3.0.1 // indirect
)

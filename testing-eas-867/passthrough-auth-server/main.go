package main

import (
	"crypto/tls"
	"flag"
	"fmt"
	"log"
	"net"
	"os"
	"os/signal"
	"syscall"
	"time"

	envoy_service_auth_v3 "github.com/envoyproxy/go-control-plane/envoy/service/auth/v3"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials"

	. "passthrough-server/server"
	. "passthrough-server/utils"
)

func main() {
	// ports
	plainPort := flag.Int("plain-port", ParseToInt("GRPC_PORT", "9080"), "Port for HTTP server")
	tlsPort := flag.Int("tls-port", ParseToInt("GRPC_TLS_PORT", "9443"), "Port for HTTPS server")

	// tls related
	httpOnly := flag.Bool("http-only", ParseToBool("HTTP_ONLY", "false"), "Only start the HTTP server")
	tlsCertFile := flag.String("tls-cert-file", EnvOr("TLS_CERT_FILE", "tls.crt"), "Path to server certificate")
	tlsKeyFile := flag.String("tls-key-file", EnvOr("TLS_KEY_FILE", "tls.key"), "Path to server private key")
	rootCaFile := flag.String("root-ca-file", EnvOr("ROOT_CA_FILE", ""), "PEM file of CAs for outbound HTTPS requests; empty to use system pool")

	flag.Parse()

	// ignore if we want insecure only
	var tlsSrv *grpc.Server
	if !*httpOnly {
		FileMustExist(*tlsCertFile, "certificate file")
		FileMustExist(*tlsKeyFile, "private key file")

		// load cert for TLS server.
		cert, err := tls.LoadX509KeyPair(*tlsCertFile, *tlsKeyFile)
		if err != nil {
			log.Fatalf("unable to load tls cert and key pair: %v", err)
		}

		rootCAs := BuildCertPool(*rootCaFile)

		tlsSrv = grpc.NewServer(
			grpc.Creds(credentials.NewTLS(&tls.Config{
				Certificates: []tls.Certificate{cert},
				ClientCAs:    rootCAs,
				RootCAs:      rootCAs,
				MinVersion:   tls.VersionTLS12,
				MaxVersion:   tls.VersionTLS13,
			})),
		)

		envoy_service_auth_v3.RegisterAuthorizationServer(tlsSrv, NewAuthServer())

		tlsLis, err := net.Listen("tcp", fmt.Sprintf(":%d", *tlsPort))
		if err != nil {
			log.Fatalf("failed to listen to %d: %v", *tlsPort, err)
		}

		log.Printf("starting a secure gRPC server on tls port %d\n", *tlsPort)

		go func() { log.Fatal(tlsSrv.Serve(tlsLis)) }()
	}

	plainSrv := grpc.NewServer()

	envoy_service_auth_v3.RegisterAuthorizationServer(plainSrv, NewAuthServer())

	plainLis, err := net.Listen("tcp", fmt.Sprintf(":%d", *plainPort))
	if err != nil {
		log.Fatalf("failed to listen to %d: %v", *plainPort, err)
	}

	log.Printf("starting an insecure gRPC server on plain port %d\n", *plainPort)

	go func() { log.Fatal(plainSrv.Serve(plainLis)) }()

	quit := make(chan os.Signal, 1)
	signal.Notify(quit, os.Interrupt, syscall.SIGTERM)
	<-quit
	grace := 5 * time.Second
	stopped := make(chan struct{})
	go func() {
		plainSrv.GracefulStop()
		if !*httpOnly && tlsSrv != nil {
			tlsSrv.GracefulStop()
		}
		close(stopped)
	}()
	select {
	case <-stopped:
	case <-time.After(grace):
		plainSrv.Stop()
		if !*httpOnly && tlsSrv != nil {
			tlsSrv.Stop()
		}
	}
}
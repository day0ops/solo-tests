package utils

import (
	"crypto/x509"
	"fmt"
	"os"
	"strconv"
)

// ParseToInt parses environment variable to int with fallback
func ParseToInt(envVar, fallback string) int {
	value := os.Getenv(envVar)
	if value == "" {
		value = fallback
	}
	
	result, err := strconv.Atoi(value)
	if err != nil {
		panic(fmt.Sprintf("invalid integer value for %s: %s", envVar, value))
	}
	return result
}

// ParseToBool parses environment variable to bool with fallback
func ParseToBool(envVar, fallback string) bool {
	value := os.Getenv(envVar)
	if value == "" {
		value = fallback
	}
	
	result, err := strconv.ParseBool(value)
	if err != nil {
		panic(fmt.Sprintf("invalid boolean value for %s: %s", envVar, value))
	}
	return result
}

// EnvOr returns environment variable value or fallback if not set
func EnvOr(envVar, fallback string) string {
	value := os.Getenv(envVar)
	if value == "" {
		return fallback
	}
	return value
}

// FileMustExist checks if file exists and panics if not
func FileMustExist(path, description string) {
	if _, err := os.Stat(path); os.IsNotExist(err) {
		panic(fmt.Sprintf("%s does not exist: %s", description, path))
	}
}

// BuildCertPool builds certificate pool from file or returns system pool
func BuildCertPool(rootCaFile string) *x509.CertPool {
	if rootCaFile == "" {
		// Use system cert pool
		pool, err := x509.SystemCertPool()
		if err != nil {
			panic(fmt.Sprintf("failed to load system cert pool: %v", err))
		}
		return pool
	}
	
	// Load custom CA file
	caCert, err := os.ReadFile(rootCaFile)
	if err != nil {
		panic(fmt.Sprintf("failed to read CA file %s: %v", rootCaFile, err))
	}
	
	pool := x509.NewCertPool()
	if !pool.AppendCertsFromPEM(caCert) {
		panic(fmt.Sprintf("failed to parse CA certificates from %s", rootCaFile))
	}
	
	return pool
}
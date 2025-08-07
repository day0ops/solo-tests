package server

import (
	"context"

	envoy_service_auth_v3 "github.com/envoyproxy/go-control-plane/envoy/service/auth/v3"
	envoy_type_v3 "github.com/envoyproxy/go-control-plane/envoy/type/v3"
	"google.golang.org/protobuf/types/known/structpb"

	"google.golang.org/genproto/googleapis/rpc/code"
	"google.golang.org/genproto/googleapis/rpc/status"
)

type server struct {
}

var _ envoy_service_auth_v3.AuthorizationServer = &server{}

func NewAuthServer() envoy_service_auth_v3.AuthorizationServer {
	return &server{}
}

func (s *server) Check(ctx context.Context, req *envoy_service_auth_v3.CheckRequest) (*envoy_service_auth_v3.CheckResponse, error) {
	errorCode := req.Attributes.Request.Http.Headers["simulate-error"]
	if errorCode == "401" {
		return DeniedResponse(), nil
	} else if errorCode == "503" {
		return ServiceUnavailableResponse(), nil
	}
	return OkResponse(), nil
}

func OkResponse() *envoy_service_auth_v3.CheckResponse {
	return &envoy_service_auth_v3.CheckResponse{
		Status: &status.Status{
			Code: int32(code.Code_OK),
		},
		HttpResponse: &envoy_service_auth_v3.CheckResponse_OkResponse{
			OkResponse: &envoy_service_auth_v3.OkHttpResponse{},
		},
		DynamicMetadata: &structpb.Struct{
			Fields: map[string]*structpb.Value{},
		},
	}
}

func DeniedResponse() *envoy_service_auth_v3.CheckResponse {
	return &envoy_service_auth_v3.CheckResponse{
		Status: &status.Status{
			Code: int32(code.Code_UNAUTHENTICATED),
		},
		HttpResponse: &envoy_service_auth_v3.CheckResponse_DeniedResponse{
			DeniedResponse: &envoy_service_auth_v3.DeniedHttpResponse{
				Status: &envoy_type_v3.HttpStatus{
					Code: envoy_type_v3.StatusCode_Unauthorized,
				},
				Body: "PERMISSION_DENIED",
			},
		},
		DynamicMetadata: &structpb.Struct{
			Fields: map[string]*structpb.Value{},
		},
	}
}

func ServiceUnavailableResponse() *envoy_service_auth_v3.CheckResponse {
	return &envoy_service_auth_v3.CheckResponse{
		Status: &status.Status{
			Code: int32(code.Code_UNAVAILABLE),
		},
		HttpResponse: &envoy_service_auth_v3.CheckResponse_DeniedResponse{
			DeniedResponse: &envoy_service_auth_v3.DeniedHttpResponse{
				Status: &envoy_type_v3.HttpStatus{
					Code: envoy_type_v3.StatusCode_ServiceUnavailable,
				},
				Body: "SERVICE_UNAVAILABLE",
			},
		},
		DynamicMetadata: &structpb.Struct{
			Fields: map[string]*structpb.Value{},
		},
	}
}
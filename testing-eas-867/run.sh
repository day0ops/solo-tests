#!/bin/bash

set -euo pipefail

cluster_name="gloo-ee-testing"
version="1.20.0-beta2-23-g335674defb"
domain="httpbin.example.com"

server_cn="demo-passthrough-auth-server"
server_secret_name="server-tls-secret"
server_namespace="demo-passthrough"

client_cn="demo"
client_namespace="gloo-system"
client_secret_name="client-tls-secret"

tls_workdir="./tls"

init() {
    if [ -z "${GLOO_GW_LICENSE_KEY:-}" ]; then
        echo "GLOO_GW_LICENSE_KEY environment variable is not set. Please set it to your Gloo Gateway license key."
        exit 1
    fi

    pushd ~/Projects/work/private/solo-projects || {
        echo "failed to change directory to ~/Projects/work/private/solo-projects. Please ensure the path exists."
        exit 1
    }

    VERSION=$version make generate-all install-build-tools docker-standard package-gloo-edge-chart || {
        echo "failed to build Gloo Edge chart. Please ensure you have the necessary dependencies installed."
        exit 1
    }

    minikube start -p $cluster_name \
        --driver=qemu \
        --container-runtime=containerd \
        --network=socket_vmnet \
        --kubernetes-version=v1.33.1 \
        --cpus=4 \
        --memory=4g || {
        echo "failed to start minikube. Please ensure minikube is installed and configured correctly."
        exit 1
    }

    minikube -p $cluster_name image load quay.io/solo-io/gloo-ee:$version
    minikube -p $cluster_name image load quay.io/solo-io/gloo-ee-envoy-wrapper:$version
    minikube -p $cluster_name image load quay.io/solo-io/extauth-ee:$version

    helm upgrade -i gloo-ee _output/helm/gloo-ee-$version.tgz \
        --namespace gloo-system \
        --create-namespace \
        --set-string license_key=$GLOO_GW_LICENSE_KEY \
        --values - <<EOF
gloo:
  discovery:
    enabled: false
global:
  extensions:
    rateLimit:
      enabled: false
observability:
  enabled: false
grafana:
  enabled: false
prometheus:
  enabled: false
gloo-fed:
  enabled: false
  glooFedApiserver:
    enable: false
EOF

    kubectl rollout status deployment gloo --namespace gloo-system || {
        echo "failed to rollout Gloo EE deployment. Please ensure the deployment is created correctly."
        exit 1
    }

    kubectl rollout status deployment gateway-proxy --namespace gloo-system || {
        echo "failed to rollout Gloo Gateway Proxy deployment. Please ensure the deployment is created correctly."
        exit 1
    }

    popd

    pushd "$(dirname "$0")/passthrough-auth-server"

    make docker-buildx-load || {
        echo "failed to build passthrough-auth-server Docker image. Please ensure you have Docker and Buildx installed."
        exit 1
    }

    popd

    minikube -p $cluster_name image load passthrough-auth-server:latest || {
        echo "failed to load passthrough-auth-server image into minikube. Please ensure the image is built correctly."
        exit 1
    }

    kubectl create ns httpbin || {
        echo "failed to create namespace 'httpbin'. It may already exist."
    }
    kubectl apply -n httpbin -f https://raw.githubusercontent.com/istio/istio/refs/heads/master/samples/httpbin/httpbin.yaml || {
        echo "failed to apply httpbin. Please ensure the httpbin is created correctly."
        exit 1
    }
    echo "done. httpbin created."
    kubectl apply -f - <<EOF
apiVersion: gloo.solo.io/v1
kind: Upstream
metadata:
  name: httpbin-upstream
  namespace: gloo-system
spec:
  kube:
    selector:
      app: httpbin
    serviceName: httpbin
    serviceNamespace: httpbin
    servicePort: 8000
EOF
}

tls_gen() {
    rm -rf "$tls_workdir"
    mkdir -p "$tls_workdir"

    pushd "$tls_workdir"

    openssl genrsa -out ca.key 4096
    openssl req -x509 -new -nodes -key ca.key -sha256 -days 3650 -out ca.crt -subj "/O=demo-ca"

    openssl genrsa -out server.key 2048
    # create a config file for the certificate with DNS SANs
    cat >server.conf <<EOF
[req]
distinguished_name = req_distinguished_name
req_extensions = v3_req
prompt = no

[req_distinguished_name]
CN = passthrough-grpc.${server_namespace}.svc.cluster.local

[v3_req]
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = @alt_names

[alt_names]
DNS.1 = passthrough-grpc.${server_namespace}.svc.cluster.local
DNS.2 = passthrough-grpc.${server_namespace}.svc
DNS.3 = passthrough-grpc
DNS.4 = localhost
EOF
    openssl req -new -key server.key -out server.csr -config server.conf
    openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out server.crt -days 365 -sha256 -extensions v3_req -extfile server.conf

    openssl genrsa -out client.key 2048
    # create a config file for the client certificate
    cat >client.conf <<EOF
[req]
distinguished_name = req_distinguished_name
req_extensions = v3_req
prompt = no

[req_distinguished_name]
CN = ${client_cn}

[v3_req]
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = clientAuth
EOF
    openssl req -new -key client.key -out client.csr -config client.conf
    openssl x509 -req -in client.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out client.crt -days 365 -sha256 -extensions v3_req -extfile client.conf

    kubectl create namespace "${server_namespace}" || {
        echo "failed to create namespace '${server_namespace}'. It may already exist."
    }

    echo "creating server-side Kubernetes secret '${server_secret_name}' in namespace '${server_namespace}'..."
    kubectl create secret generic "${server_secret_name}" \
        --from-file=tls.crt=server.crt \
        --from-file=tls.key=server.key \
        --from-file=ca.crt=ca.crt \
        --namespace="${server_namespace}" \
        --dry-run=client -o yaml | kubectl apply -f -

    echo "creating client-side Kubernetes secret '${client_secret_name}' in namespace '${client_namespace}'..."
    kubectl apply -f - <<EOF
apiVersion: v1
kind: Secret
type: kubernetes.io/tls
metadata:
  name: ${client_secret_name}
  namespace: ${client_namespace}
data:
    tls.crt: $(cat client.crt | base64 | tr -d '\n')
    tls.key: $(cat client.key | base64 | tr -d '\n')
    ca.crt: $(cat ca.crt | base64 | tr -d '\n')
EOF

    popd

    kubectl apply -n $server_namespace -f passthrough-auth-server/k8s/deploy.yaml || {
        echo "failed to apply passthrough-auth-server deployment. Please ensure the deployment is created correctly."
        exit 1
    }
}

clean() {
    minikube -p $cluster_name delete || {
        echo "failed to delete minikube cluster. Please ensure minikube is running."
        exit 1
    }
    exit 0
}

for arg in "$@"; do
    case "$arg" in
    --init)
        init
        tls_gen
        ;;
    --clean)
        clean
        ;;
    esac
done

# ---------------------------------------------------------------------------------------------------------------
# First test execution (without TLS)

printf "\n\n%s\n\n" "------> First test execution (plain HTTP) <------"

kubectl apply -f - <<EOF
apiVersion: enterprise.gloo.solo.io/v1
kind: AuthConfig
metadata:
  name: passthrough-auth-config
  namespace: gloo-system
spec:
  configs:
    - passThroughAuth:
        grpc:
          address: passthrough-grpc.${server_namespace}.svc.cluster.local:9080
          connectionTimeout: 3s
EOF

kubectl apply -f - <<EOF
apiVersion: gateway.solo.io/v1
kind: VirtualService
metadata:
  name: httpbin
  namespace: gloo-system
spec:
  virtualHost:
    domains:
      - "$domain"
    routes:
      - matchers:
        - prefix: /
        routeAction:
          single:
            upstream:
              name: httpbin-upstream
              namespace: gloo-system
    options:
      extauth:
        configRef:
          name: passthrough-auth-config
          namespace: gloo-system
EOF

sleep 10

gwaddr=$(minikube -p $cluster_name service -n gloo-system gateway-proxy --url | head -n 1)

# curl -iv -o /dev/null -w "%{http_code}" -H "host: $domain" \
#     $gwaddr/get
status_code=$(curl -s -o /dev/null -w "%{http_code}" -H "host: $domain" \
    $gwaddr/get)

if [[ "$status_code" = "200" ]]; then
    printf "\n%s\n" "------> Result: pass (status = 200) <------"
else
    printf "\n%s\n" "------> Result: fail with status: $status_code <------"
fi

# ---------------------------------------------------------------------------------------------------------------

# ---------------------------------------------------------------------------------------------------------------
# This test tests the TLS configuration for the passthrough auth server.

printf "\n\n%s\n\n" "------> Second test execution (TLS) <------"

kubectl delete -n gloo-system authconfig passthrough-auth-config || {
    echo "failed to delete existing passthrough-auth-config. It may not exist."
}

sleep 5

kubectl apply -f - <<EOF
apiVersion: enterprise.gloo.solo.io/v1
kind: AuthConfig
metadata:
  name: passthrough-auth-config
  namespace: gloo-system
spec:
  configs:
    - passThroughAuth:
        grpc:
          address: passthrough-grpc.${server_namespace}.svc.cluster.local:9443
          connectionTimeout: 3s
          tlsConfig:
            secretRef:
              name: ${client_secret_name}
              namespace: ${client_namespace}
EOF

kubectl apply -f - <<EOF
apiVersion: gateway.solo.io/v1
kind: VirtualService
metadata:
  name: httpbin
  namespace: gloo-system
spec:
  virtualHost:
    domains:
      - "$domain"
    routes:
      - matchers:
        - prefix: /
        routeAction:
          single:
            upstream:
              name: httpbin-upstream
              namespace: gloo-system
    options:
      extauth:
        configRef:
          name: passthrough-auth-config
          namespace: gloo-system
EOF

sleep 10

gwaddr=$(minikube -p $cluster_name service -n gloo-system gateway-proxy --url | head -n 1)

# curl -iv -o /dev/null -w "%{http_code}" -H "host: $domain" \
#     $gwaddr/get
status_code=$(curl -s -o /dev/null -w "%{http_code}" -H "host: $domain" \
    $gwaddr/get)

if [[ "$status_code" = "200" ]]; then
    printf "\n%s\n" "------> Result: pass (status = 200) <------"
else
    printf "\n%s\n" "------> Result: fail with status: $status_code <------"
fi

# ---------------------------------------------------------------------------------------------------------------

# ---------------------------------------------------------------------------------------------------------------
# This test should force a failure given the client certificate is not valid for the passthrough auth server.

printf "\n\n%s\n\n" "------> Third test execution (invalid client cert) <------"

pushd "$tls_workdir"

openssl genrsa -out invalid_ca.key 4096
openssl req -x509 -new -nodes -key invalid_ca.key -sha256 -days 3650 -out invalid_ca.crt -subj "/CN=invalid-ca"

openssl genrsa -out invalid_client.key 2048
# create a config file for the client certificate
cat >invalid_client.conf <<EOF
[req]
distinguished_name = req_distinguished_name
req_extensions = v3_req
prompt = no

[req_distinguished_name]
CN = foo.bar.com

[v3_req]
keyUsage = keyEncipherment, dataEncipherment
extendedKeyUsage = clientAuth
EOF
openssl req -new -key invalid_client.key -out invalid_client.csr -config invalid_client.conf
openssl x509 -req -in invalid_client.csr -CA invalid_ca.crt -CAkey invalid_ca.key -CAcreateserial -out invalid_client.crt -days 365 -sha256 -extensions v3_req -extfile invalid_client.conf

kubectl apply -f - <<EOF
apiVersion: v1
kind: Secret
type: kubernetes.io/tls
metadata:
  name: invalid-${client_secret_name}
  namespace: ${client_namespace}
data:
    tls.crt: $(cat invalid_client.crt | base64 | tr -d '\n')
    tls.key: $(cat invalid_client.key | base64 | tr -d '\n')
    ca.crt: $(cat invalid_ca.crt | base64 | tr -d '\n')
EOF

popd

kubectl delete -n gloo-system authconfig passthrough-auth-config || {
    echo "failed to delete existing passthrough-auth-config. It may not exist."
}

sleep 5

kubectl apply -f - <<EOF
apiVersion: enterprise.gloo.solo.io/v1
kind: AuthConfig
metadata:
    name: passthrough-auth-config
    namespace: gloo-system
spec:
  configs:
    - passThroughAuth:
        grpc:
          address: passthrough-grpc.${server_namespace}.svc.cluster.local:9443
          connectionTimeout: 3s
          tlsConfig:
            secretRef:
              name: invalid-${client_secret_name}
              namespace: ${client_namespace}
EOF

sleep 10

gwaddr=$(minikube -p $cluster_name service -n gloo-system gateway-proxy --url | head -n 1)

# curl -iv -o /dev/null -w "%{http_code}" -H "host: $domain" \
#     $gwaddr/get
status_code=$(curl -s -o /dev/null -w "%{http_code}" -H "host: $domain" \
    $gwaddr/get)

if [[ "$status_code" = "403" ]]; then
    printf "\n%s\n" "------> Result: as expected status = forbidden <------"
else
    printf "\n%s\n" "------> Result: fail with status: $status_code <------"
fi

# ---------------------------------------------------------------------------------------------------------------

# ---------------------------------------------------------------------------------------------------------------
# Testing failure mode = true

printf "\n\n%s\n\n" "------> Fourth test execution (failureModeAllow = true) <------"

kubectl delete -n gloo-system authconfig passthrough-auth-config || {
    echo "failed to delete existing passthrough-auth-config. It may not exist."
}

sleep 5

kubectl apply -f - <<EOF
apiVersion: enterprise.gloo.solo.io/v1
kind: AuthConfig
metadata:
    name: passthrough-auth-config
    namespace: gloo-system
spec:
  configs:
    - passThroughAuth:
        grpc:
          address: passthrough-grpc.${server_namespace}.svc.cluster.local:9443
          connectionTimeout: 3s
          tlsConfig:
            secretRef:
              name: invalid-${client_secret_name}
              namespace: ${client_namespace}
        failureModeAllow: true
EOF

sleep 10

gwaddr=$(minikube -p $cluster_name service -n gloo-system gateway-proxy --url | head -n 1)

# curl -iv -o /dev/null -w "%{http_code}" -H "host: $domain" \
#     $gwaddr/get
status_code=$(curl -s -o /dev/null -w "%{http_code}" -H "host: $domain" \
    $gwaddr/get)

if [[ "$status_code" = "200" ]]; then
    printf "\n%s\n" "------> Result: pass (status = 200) <------"
else
    printf "\n%s\n" "------> Result: fail with status: $status_code <------"
fi

# ---------------------------------------------------------------------------------------------------------------

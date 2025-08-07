# Tests suite to demonstrate eas-867

This demonstrates the mTLS support in passthrough auth server.

Uses `minikube` to install Gloo Gateway and deploys a passthrough auth server with TLS configuration.

## Execution steps

This step builds locally and loads the images onto `minikube` before running the tests.

```bash
./run.sh --init
```

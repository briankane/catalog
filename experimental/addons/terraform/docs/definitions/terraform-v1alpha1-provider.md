The component gives terraform-controller a cloud's credentials as a Provider, read from a Secret that something other
than VelaUX makes: an ExternalSecret from the [external-secrets addon](/addons/catalog/external-secrets/), a sealed
Secret, or GitOps. A `configuration` names it in `provider`, with the app's namespace. For credentials typed in by
hand, a Config from one of the addon's `terraform-provider-*` templates is the simpler way: see the
[guide](/addons/catalog/terraform/guide#credentials).

The Secret is the contract. It sits in the app's namespace, and its key (`credentials` unless `credentialsSecret.key`
says otherwise) holds YAML in the shape terraform-controller reads for the cloud:

| Cloud | Keys |
| --- | --- |
| `aws` | `awsAccessKeyID`, `awsSecretAccessKey`, `awsSessionToken` (optional) |
| `azure` | `armClientID`, `armClientSecret`, `armSubscriptionID`, `armTenantID` |
| `gcp` | `gcpCredentialsJSON` (the service account's JSON key), `gcpProject` |
| `alibaba` | `accessKeyID`, `accessKeySecret`, `securityToken` (optional) |
| `tencent` | `secretID`, `secretKey` |
| `custom` | any: each key reaches the Terraform Jobs as an environment variable of that name |

The component never takes a credential itself, so none reaches the Application or KubeVela's records of what it
applied. Its status is healthy once terraform-controller has read the credentials. It is unhealthy while the Secret or
its key is missing or the YAML doesn't parse, naming the Secret and key it reads.

## Example

Make the Secret, here by hand:

```shell
kubectl create namespace shop
kubectl -n shop create secret generic aws-creds --from-file=credentials=./aws-credentials.yaml
```

Then the Provider, and a `configuration` running with it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: cloud
  namespace: shop
spec:
  components:
    - name: aws
      type: terraform/v1alpha1/provider
      properties:
        cloud: aws
        region: eu-west-1
        credentialsSecret:
          name: aws-creds
    - name: queue
      type: terraform/v1alpha1/configuration
      dependsOn:
        - aws
      properties:
        provider:
          name: aws
          namespace: shop
        source:
          hcl: |
            resource "aws_sqs_queue" "orders" {
              name = "shop-orders"
            }
            output "url" {
              value = aws_sqs_queue.orders.url
            }
        connectionSecret: orders-queue
```

`vela status cloud -n shop` shows `Ready: aws in eu-west-1` for `aws` once terraform-controller has read the Secret.

The component applies a Terraform module, written inline as HCL or kept in a git repository, as a terraform-controller
Configuration. The controller runs `terraform apply` in a Job with the credentials of the Provider it names, keeps the
state in a Secret in `vela-system`, and writes the module's outputs to the Secret `connectionSecret` names, in the
app's namespace, where a workload reads them with `secretKeyRef`. Deleting the component runs `terraform destroy`,
unless `deleteResource` is false.

Its status is healthy once the apply has finished for the latest change, and says which region it applied in and how
many outputs it wrote. The details name the outputs, never their values: read those from the connection Secret. Until
then it is unhealthy with the controller's message, such as `Authorizing: provider not found`. HCL that doesn't apply
is the exception: terraform-controller 0.9 never spots the error in the Job's log, so the component stays
`ProvisioningAndChecking` while the Job retries, and only the log says why:

```shell
kubectl -n <namespace> logs job/<component>-apply
```

Some things to know:

- **Credentials go in a Provider, never in the HCL or the variables**: both are stored in the Application. A module
  whose providers need no credentials, such as `random` or `null`, sets `noCredentials: true` instead.
- **State** is kept in the Secret `tfstate-default-<namespace>-<component>` in `vela-system`, so two apps can use the
  same component name. `backend` keeps it under a suffix of your own, or in an S3 bucket.
- **Outputs are in the Configuration's own status as plain text**, sensitive ones included (terraform-controller#82),
  so anyone who can read Configurations in the namespace can read them. The Application's status never carries them.
- A change to the HCL or the variables runs a new apply. A change to the addon's `runner` waits for the next one.
- **Deleting it runs `terraform destroy`, and waits for it.** HCL that never applied can't be destroyed either, so the
  deletion waits for good: set `forceDelete: true` on the component, or on the Configuration if the Application is
  already being deleted, and the controller lets it go without a destroy.

## Examples

A random pet name, written to a Secret and read by a web service:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: pet-name
  namespace: default
spec:
  components:
    - name: pet-name
      type: terraform/v1alpha1/configuration
      properties:
        noCredentials: true
        source:
          hcl: |
            resource "random_pet" "name" {
              length = 2
            }
            resource "random_password" "token" {
              length = 16
            }
            output "name" {
              value = random_pet.name.id
            }
            output "token" {
              value     = random_password.token.result
              sensitive = true
            }
        connectionSecret: pet-name
    - name: hello
      type: webservice
      dependsOn:
        - pet-name
      properties:
        image: busybox:1.36
        cmd:
          - sh
          - -c
          - echo "hello, $PET" && sleep 3600
        env:
          - name: PET
            valueFrom:
              secretKeyRef:
                name: pet-name
                key: name
```

`vela status pet-name` shows `Available, 2 outputs` for `pet-name` once the apply Job has finished, and `hello` starts
after it, since it depends on it. The Secret `pet-name` holds `name` and `token`.

An S3 bucket from the community module in git, with the credentials of the Provider `aws` that a
`terraform-provider-aws` Config made in `shop` with `name=aws` writes beside it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: media
  namespace: shop
spec:
  components:
    - name: media-bucket
      type: terraform/v1alpha1/configuration
      properties:
        provider:
          name: aws
          namespace: shop
        region: eu-west-1
        source:
          git:
            url: https://github.com/terraform-aws-modules/terraform-aws-s3-bucket.git
            ref:
              tag: v4.6.0
        variables:
          bucket: shop-media-eu-west-1
          force_destroy: true
        connectionSecret: media-bucket
```

The module's outputs, such as `s3_bucket_arn`, land in the Secret `media-bucket` in `shop`.

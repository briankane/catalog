The step scans images before anything runs them. It makes a CronJob of the images in `namespace`, suspended so it never
runs a Pod, which Trivy Operator scans from its spec as it scans any workload. Once each image has a report, the step
deletes the CronJob, its reports going with it, and fails the workflow on vulnerabilities or exposed secrets at
`failOn` or above, naming the counts, the image and the worst IDs:

```
22 CRITICAL in nginx:1.21 (CVE-2021-22945, CVE-2022-32207, CVE-2022-32221)
```

So it goes ahead of the deploy, and a failure stops the image from ever running. `onFindings: warn` lets the workflow
carry on with the same message, and `failOn: none` never fails. The step's `message` output is that text, for a
`notification` step; `summary` has the counts per severity, the exposed secrets and the images.

`scan-check` is its partner after the deploy: it reads the reports of what's running, so it sees the images exactly as
deployed, but only once they're up. Use `image-check` where an image mustn't run at all with a finding, and
`scan-check` to keep a bad deploy from going any further.

What it needs:

- Trivy Operator in `image` scan mode, the addon's default. In `filesystem` mode the operator reads images from running
  Pods only, so it never scans the CronJob; the step fails at once, saying so.
- Trivy Operator watching `namespace`: in the addon's `targetNamespaces`, when that's set, and not in
  `excludeNamespaces`.
- The images pullable by Trivy from their registry. For a private registry, name the Secrets holding its login in
  `imagePullSecrets`, as a Pod would, in `namespace`. An image loaded onto the nodes alone, with no registry behind it,
  can't be scanned this way.

Bound the wait with the step's `timeout`. A first scan takes a minute or two, longer for a large image and the first
time a cluster downloads Trivy's database. A scan Job the operator killed at the addon's `scanJobTimeout` fails the
step, naming the Job: raise `scanJobTimeout`. If the step times out first, the CronJob stays, owned by the Application,
and the next run with the same images picks up its reports; deleting the Application deletes it.

## Example

Scan the training image, and only run it with nothing CRITICAL in it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: training
  namespace: ml-team
spec:
  components:
    - name: train
      type: webservice
      properties:
        image: registry.example.com/ml-team/ray:2.61.0-p1
        imagePullSecrets: [registry-login]
  workflow:
    steps:
      - name: scan
        type: trivy-operator/v1alpha1/image-check
        timeout: 20m
        properties:
          images: [registry.example.com/ml-team/ray:2.61.0-p1]
          imagePullSecrets: [registry-login]
      - name: train
        type: apply-component
        properties:
          component: train
```

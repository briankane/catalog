The step goes after the deploy. It reads where each component landed from the Application's own status, and on each
of those clusters lists the component's Pods and the reports Trivy Operator wrote for their controllers: a
ReplicaSet's, a StatefulSet's or a DaemonSet's. A Pod whose controller is another operator's, such as a KubeRay
RayCluster's or a Kruise CloneSet's, is scanned as a Pod, and so is a bare Pod: the step reads the Pod's own reports. It matches a report to its workload by owner,
so a long workload name, which the operator hashes in its labels, makes no difference.

Until every container has a report, the step waits, saying which it's waiting for; bound the wait with the step's
`timeout`. A first scan takes a minute or two, longer the first time a cluster downloads Trivy's database.

While it waits, it also reads the operator's scan Job for each workload not yet reported on. A scan Job the operator
killed at the addon's `scanJobTimeout` fails the step, naming the Job, since the same image would only time out again:
raise `scanJobTimeout`, or for a large image set the addon's `scanMode` to `filesystem`. A scan Job that failed some
other way is named in the waiting message, and trivy-operator's logs say why. The operator deletes a finished scan Job
at once, so the step sees a failure while the operator runs the Job again, from the events on it, which Kubernetes
keeps for an hour. Then it
adds up the findings at `failOn` or above, vulnerabilities and, with `secrets`, exposed secrets, and fails the
workflow naming the counts, the image and the worst IDs:

```
web: 2 CRITICAL in nginx:1.21 (CVE-2023-23914, CVE-2023-38545)
```

`onFindings: warn` lets the workflow carry on with the same message, and `failOn: none` never fails, reporting every
count. The step's `message` output is that text, for a `notification` step; `summary` has the counts per severity,
the exposed secrets and the images read.

A Job's Pods are named as not scanned, never waited on: Trivy Operator reports a Job a CronJob runs against the
CronJob, which the step doesn't follow. The operator scans what's running, so the image is deployed by
the time the step has anything to say: what a failure stops is the rest of the workflow.

## Example

Deploy, wait for the scan, fail on anything HIGH or worse, and tell the team either way:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: storefront
  namespace: shop
spec:
  components:
    - name: web
      type: webservice
      properties:
        image: nginx:1.21
        ports:
          - port: 80
  workflow:
    steps:
      - name: deploy
        type: deploy
      - name: scan
        type: trivy-operator/v1alpha1/scan-check
        timeout: 15m
        properties:
          failOn: HIGH
        outputs:
          - name: findings
            valueFrom: message
      - name: tell-the-team
        type: notification
        if: always
        inputs:
          - from: findings
            parameterKey: slack.message.text
        properties:
          slack:
            url:
              secretRef:
                name: slack-webhook
                key: url
```

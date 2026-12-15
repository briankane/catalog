The trait stops the named Falco rules alerting on this component's pods, for a workload that does by design what a
rule looks for, such as an agent reading credentials or a debug image with a shell. It matches the component's pods
by the labels KubeVela puts on every pod it makes (the namespace, the Application and the component), so it holds
through rollouts and scaling. `processes` narrows it to those processes in the pods.

It writes a Rulesfile into the falco addon's namespace that appends an exception to each rule, loaded at 80, after
every rules file a rule could come from. The rule must be loaded: naming one that isn't makes Falco refuse the set it's
reloading, as with the `rules` component's `disable`, and the trait still shows healthy. Check Falco's log for
`hot restart failure` after a change.

Its status is the Rulesfile's, never the workload's (a trait sees only what it makes), and names the rules it skips.
Removing the trait, or the component, removes the exception.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: web
      type: webservice
      properties:
        image: nginx:1.27
      traits:
        - type: falco/v1alpha1/exception
          properties:
            rules:
              - Read sensitive file untrusted
            processes: [vault-agent]
```

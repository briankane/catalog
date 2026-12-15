The component makes a Gatekeeper ConstraintTemplate of your own: a policy, in CEL or in Rego, and the kind of
constraint it makes. Gatekeeper compiles it in every one of its pods and makes a CRD for the kind, named the kind in
lower case. A template on its own checks nothing: a `gatekeeper/v1alpha1/constraint` component of its kind says where
it holds and with what parameters.

A CEL template's validations read the object as `object`, what it replaces as `oldObject`, the constraint's
parameters as `variables.params`, and whichever of the two objects is set as `variables.anyObject`. Gatekeeper also
generates a ValidatingAdmissionPolicy for it, with a binding per constraint, so the API server enforces it itself,
while Gatekeeper is down too, and whatever the addon's `failurePolicy` says. A Rego template is the classic
form: a package with `violation` rules, as the gatekeeper-library's are written.

Templates are cluster scoped, so the template is named its kind, whichever Application it's in, and two
Applications can't both make one. Deleting a template deletes its CRD, and with it every constraint of its kind,
whichever Application made them.

The component is healthy once every Gatekeeper pod has compiled it. A CEL expression or Rego that doesn't compile
shows Gatekeeper's own error in the status.

## Example

Containers may not use an image's `latest` tag, in any namespace Gatekeeper checks. The constraint waits for the
template, whose CRD it needs:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: no-latest
  namespace: platform
spec:
  components:
    - name: no-latest-template
      type: gatekeeper/v1alpha1/policy
      properties:
        kind: K8sNoLatest
        engine:
          cel:
            variables:
              - name: containers
                expression: "has(object.spec.containers) ? object.spec.containers : []"
            validations:
              - expression: "variables.containers.all(c, !c.image.endsWith(':latest'))"
                message: images must not use the latest tag
    - name: no-latest
      type: gatekeeper/v1alpha1/constraint
      dependsOn:
        - no-latest-template
      properties:
        kind: K8sNoLatest
        match:
          kinds:
            - kinds:
                - Pod
```

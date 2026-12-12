## Example

Only the shop's front end, running as the service account `web`, may reach the backend, and only on 8080:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: backend
  namespace: shop
spec:
  components:
    - name: backend
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
      traits:
        - type: istio/v1alpha1/mesh
        - type: istio/v1alpha1/authorization-policy
          properties:
            rules:
              - from:
                  serviceAccounts:
                    - name: web
                to:
                  ports: [8080]
```

Once a component has an ALLOW policy, anything no ALLOW policy lets through is denied. Callers are known by the
identity mutual TLS gives them, so the caller needs to be in the mesh too.

## HTTP rules

Methods and paths are HTTP, which ztunnel, carrying ambient traffic, doesn't see. In ambient mode, enforce them at a
waypoint: run one with `istio/v1alpha1/waypoint`, give the component's mesh trait `waypoint`, and set `at: waypoint`.
With a sidecar, leave `at` as it is.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: catalog
  namespace: shop
spec:
  components:
    - name: shop-waypoint
      type: istio/v1alpha1/waypoint
    - name: catalog
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
        ports:
          - port: 9898
            expose: true
      traits:
        - type: istio/v1alpha1/mesh
          properties:
            waypoint: shop-waypoint
        - type: istio/v1alpha1/authorization-policy
          properties:
            at: waypoint
            rules:
              - from:
                  namespaces: [shop]
                to:
                  methods: [GET]
                  paths: [/api/*]
```

At `waypoint`, the policy targets the component's Service, named after it, so the component needs one. A policy with
HTTP rules left at the workload in ambient mode shows unhealthy with Istio's reason, as ztunnel can't enforce them.

`denyAll: true`, with no rules, refuses every request to the component; `action: DENY` refuses what its rules match,
ahead of any ALLOW.

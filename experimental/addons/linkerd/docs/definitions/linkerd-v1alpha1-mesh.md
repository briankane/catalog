## Example

The bookshop's web front end and its API, both in the mesh. Every call from web to api then goes over mutual TLS, with
each side's identity taken from its service account, and Linkerd counts each request's success and latency. The API's
proxy gets a little less than the mesh's default:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: books
  namespace: books
spec:
  components:
    - name: web
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
        cmd: [./podinfo, --backend-url=http://api:9898/echo]
        ports:
          - port: 9898
            expose: true
      traits:
        - type: service-account
          properties:
            name: web
            create: true
        - type: linkerd/v1alpha1/mesh
    - name: api
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
        ports:
          - port: 9898
            expose: true
      traits:
        - type: linkerd/v1alpha1/mesh
          properties:
            proxyResources:
              requests:
                cpu: 10m
                memory: 20Mi
```

The trait annotates the pod template `linkerd.io/inject: enabled`, so the pods roll once and come back with a
`linkerd-proxy` container. Linkerd runs it as a native sidecar, so Jobs still finish.

## Ray clusters

The trait applies to the kuberay addon's RayClusters, RayJobs and RayServices as well as to Deployments, StatefulSets,
DaemonSets, Jobs and CronJobs. On a Ray cluster it annotates the head's pod template and every worker group's, so the
whole cluster joins: Ray Serve runs a proxy on every node, and a worker left out would answer on Serve's port with no
policy in front of it.

A RayJob's submitter Job stays out of the mesh. KubeRay builds it, and it calls the head's dashboard from outside the
mesh, as the operator does, so a port they call needs those callers let in; for Serve's health check that's `openPaths`,
on [`linkerd/v1alpha1/authorization`](linkerd-v1alpha1-authorization.md#paths-open-to-any-caller), which shows a
meshed RayService.

## What its status says

A trait sees only its own outputs, and this one has none: its message says what it asked for, not what the pods have.
See whether they have their proxies with:

```shell
kubectl get pods -n books -o jsonpath='{range .items[*]}{.metadata.name}: {.spec.initContainers[*].name}{"\n"}{end}'
```

Each meshed pod lists `linkerd-proxy`. With the linkerd CLI, `linkerd check --proxy -n books` checks them all.

## Ingress mode

A gateway's own pods (Envoy Gateway, Traefik, NGINX Gateway Fabric) join the mesh in ingress mode, `inject: ingress`,
so the proxy routes each request by its Host header rather than by the address the gateway picked. Those pods belong
to the gateway's addon, so set the annotation `linkerd.io/inject: ingress` through that addon's pod annotations rather
than with this trait.

## One mesh per workload

The trait conflicts with `istio/v1alpha1/mesh`: a pod in both meshes would carry two proxies, each redirecting the
other's traffic. Run one mesh per cluster; across a fleet, each addon's `clusters` places it.

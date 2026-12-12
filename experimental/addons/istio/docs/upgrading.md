## Upgrading from 1.0.2

The istio addon 1.0.2 installed Istio 1.11.1 through the fluxcd addon, from a chart on `charts.kubevela.net`, which
no longer resolves. So 1.0.2 can't be enabled any more, and an install of it can't be repaired in place. Istio 1.11 is
21 minors behind 1.32, and Istio upgrades one minor at a time in place, or two through a canary, so no upgrade reaches
1.32 from it, with this addon or by hand. Moving to 2.0.0 is a reinstall: take 1.0.2's Istio out, then upgrade.

The upgrade refuses while 1.0.2's Istio is there, on each cluster, before it changes anything, naming this page. It
looks for 1.0.2's HelmRelease `istio` in `vela-system`, on either Flux API version. It also keeps the `istio-system`
namespace 1.0.2 created, rather than deleting it with the old Application, as the new control plane installs into it.

While Istio is out, nothing in the mesh is: sidecars keep their last configuration and certificates until those expire,
within a day, and stop accepting changes. Plan a window for it.

1. Save the Istio objects you wrote, to apply again after (1.32 still serves the `v1alpha3` and `v1beta1` APIs 1.11
   used, alongside `v1`):

   ```shell
   for k in virtualservices destinationrules gateways serviceentries sidecars envoyfilters \
            peerauthentications requestauthentications authorizationpolicies; do
     kubectl get "$k.networking.istio.io" -A -o yaml 2>/dev/null || kubectl get "$k.security.istio.io" -A -o yaml
   done > istio-1.11-objects.yaml
   ```

2. Stop Flux reconciling 1.0.2's release, so it doesn't put Istio back:

   ```shell
   kubectl -n vela-system patch helmrelease istio --type merge -p '{"spec":{"suspend":true}}'
   ```

3. Uninstall Istio 1.11, and delete the HelmRelease. Where 1.0.2 never got its chart, as on any install since
   `charts.kubevela.net` went, Helm says the release is not found, and there is nothing to uninstall:

   ```shell
   helm uninstall istio-system-istio -n istio-system
   kubectl -n vela-system delete helmrelease istio
   ```

4. Delete what Helm leaves of 1.11: its webhook configurations, which would refuse writes to Istio's objects with
   nothing behind them.

   ```shell
   kubectl get mutatingwebhookconfiguration,validatingwebhookconfiguration -o name | grep -i istio | xargs -r kubectl delete
   ```

5. Check whether 1.11's CRDs are still there (`kubectl get crd | grep istio.io`). 1.0.2's chart is gone, so where it
   kept them can't be read any more. Either way is fine: 2.0.0's base chart takes them over, or installs them afresh.

6. Upgrade, then apply what you saved:

   ```shell
   vela addon upgrade istio
   kubectl apply -f istio-1.11-objects.yaml
   ```

7. Restart the workloads that had sidecars, so they get 1.32's, or move them to ambient with the
   `istio/v1alpha1/mesh` trait.

On a cluster 1.0.2 reached through its runtime clusters, do steps 2 to 5 on each.

### 1.0.2's traits

`istio-vs`, `istio-gateway` and `canary-traffic` stay, deprecated, rendering as they did, so Applications using them
carry on. They still write `networking.istio.io/v1alpha3` objects, which 1.32 serves.

`istio-gateway` selects ingress gateway pods labelled `istio: ingressgateway`, which 2.0.0 doesn't install, so it routes
nothing until you run one. Move to the Gateway API instead: a `gateway-api/v1alpha1/gateway` with
`gatewayClassName: istio`, from which Istio runs its own proxy, and a `gateway-api/v1alpha1/http-route` on the
component, as in [Ingress](/addons/catalog/istio/#ingress).

| 1.0.2 trait | Use instead |
| --- | --- |
| `istio-gateway` | `gateway-api/v1alpha1/gateway` (`gatewayClassName: istio`) and `gateway-api/v1alpha1/http-route` |
| `istio-vs` | `gateway-api/v1alpha1/http-route`, on a Gateway of class `istio` |
| `canary-traffic` | kept for the canary-rollout-istio addon, which uses it |

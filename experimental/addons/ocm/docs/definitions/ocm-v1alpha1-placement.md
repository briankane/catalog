The component asks Open Cluster Management to choose clusters for an Application: an OCM `Placement` in the
Application's namespace, choosing from the cluster sets bound there by a `ManagedClusterSetBinding`, narrowed by
`labels` and `claims`, up to `numberOfClusters`, ranked by `prioritizers`. OCM's placement controller does the
choosing, on the hub, and keeps choosing: a cluster that joins and matches is added, one that leaves is dropped.

It's healthy once OCM has chosen as many clusters as asked, and its status says how many: `2 of 3 clusters selected:
NotAllDecisionsScheduled` while fewer match. On its own it deploys nothing. The `ocm/v1alpha1/deploy` step delivers
components to what it chose, and the `ocm/v1alpha1/placement-decision` source reads the choice.

A cluster set is seen only where it's bound. A platform team binds a set to a team's namespace with a
`ManagedClusterSetBinding` of the set's name; the addon binds `global`, which holds every cluster, in its own namespace
only.

## Example

Two of the edge clusters, spread across them, for the `web` component:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: edge
      type: ocm/v1alpha1/placement
      properties:
        clusterSets: [global]
        numberOfClusters: 2
        labels:
          tier: edge
        prioritizers:
          - builtIn: Spread
    - name: web
      type: webservice
      properties:
        image: nginx:1.29
  workflow:
    steps:
      - name: place
        type: apply-component
        properties:
          component: edge
      - name: deploy
        type: ocm/v1alpha1/deploy
        properties:
          placement: edge
          components: [web]
```

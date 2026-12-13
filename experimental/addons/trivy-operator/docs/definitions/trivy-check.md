`trivy-check` is the 3.x addon's step, kept exactly as it shipped so the Applications using it keep working. It reads
a Deployment's current ReplicaSet in the Application's namespace, waits until no scan Job for it is left in
`trivy-system`, and gives the findings at `level` as YAML in `result.message`, for a `notification` step. It never
fails the workflow, reads the hub alone, and only knows the namespace `trivy-system`.

Use [`scan-check`](/addons/catalog/trivy-operator/definitions/trivy-operator-v1alpha1-scan-check) instead: it checks
every cluster a component runs on, waits for the scan itself, and can fail the workflow. [Upgrading from
3.1.2](/addons/catalog/trivy-operator/upgrading#what-changes) shows the swap.

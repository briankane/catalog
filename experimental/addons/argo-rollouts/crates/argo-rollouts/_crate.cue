// The crate shipped inside the argo-rollouts addon. Users write argo-rollouts/<line>/<name>.
crate:   "argo-rollouts"
version: "1.0.0"

// The addon places itself with two topology policies; the crate's definitions follow the controller, not the hub's
// resource tree rules.
runtimeClusters: fromPolicy: "deploy-argo-rollouts"

// The crate shipped inside the kuberay addon. Users write kuberay/<line>/<name>.
crate:   "kuberay"
version: "1.0.0"

// The addon places itself with two topology policies; the crate's definitions follow KubeRay, not the hub's resource
// tree rules.
runtimeClusters: fromPolicy: "deploy-kuberay"

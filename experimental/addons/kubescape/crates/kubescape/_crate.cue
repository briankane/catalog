// The crate shipped inside the kubescape addon. Users write kubescape/<line>/<name>.
crate:   "kubescape"
version: "1.0.0"
// Kubescape runs on the clusters of the addon's topology policy; the definitions are installed on the hub either way.
runtimeClusters: fromPolicy: "deploy-kubescape"

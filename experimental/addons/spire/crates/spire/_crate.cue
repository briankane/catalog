// The crate shipped inside the spire addon. Users write spire/<line>/<name>.
crate:   "spire"
version: "1.0.0"
// SPIRE runs on the clusters of the addon's topology policy; the definitions are installed on the hub either way.
runtimeClusters: fromPolicy: "deploy-spire"

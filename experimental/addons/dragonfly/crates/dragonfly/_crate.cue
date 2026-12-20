// The crate shipped inside the dragonfly addon. Users write dragonfly/<line>/<name>.
crate:   "dragonfly"
version: "1.0.0"
// Dragonfly runs on the clusters of the addon's topology policy; the definitions are installed on the hub either way.
runtimeClusters: fromPolicy: "deploy-dragonfly"

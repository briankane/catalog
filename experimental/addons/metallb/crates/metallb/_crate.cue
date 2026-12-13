// The crate shipped inside the metallb addon. Users write metallb/<line>/<name>.
crate:   "metallb"
version: "1.0.0"

// MetalLB's CRDs are on every cluster the addon installs on.
runtimeClusters: fromPolicy: "metallb"

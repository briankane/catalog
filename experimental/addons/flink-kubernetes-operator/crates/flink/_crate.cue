// The crate shipped inside the flink-kubernetes-operator addon. Users write flink/<line>/<name>.
crate:   "flink"
version: "1.0.0"
// The operator, and so the CRDs the definitions render, runs where the chart goes; the tree rules go to the hub.
runtimeClusters: fromPolicy: "deploy-flink-kubernetes-operator"

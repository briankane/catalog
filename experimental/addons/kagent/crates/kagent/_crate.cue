// The crate shipped inside the kagent addon. Users write kagent/<line>/<name>.
crate:   "kagent"
version: "2.0.0"
// Placed where kagent is: line 1.x's other topology puts its database in kagent's namespace.
runtimeClusters: fromPolicy: "deploy-kagent"

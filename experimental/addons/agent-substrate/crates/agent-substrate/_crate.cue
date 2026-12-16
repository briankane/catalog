// The crate shipped inside the agent-substrate addon. Users write agent-substrate/<line>/<name>.
crate:   "agent-substrate"
version: "1.0.0"
// Placed where the charts are: the addon's other topology puts its database in ate-system.
runtimeClusters: fromPolicy: "deploy-agent-substrate"

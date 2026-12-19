// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
crates: vitess: lines: v1alpha1: {}

// One operator minor per Vitess major, each upgrading one minor at a time and never back: a cluster keeps its Vitess
// major across the move, so the next operator must still run it.
upgrades: {
	version: parameter.version
	defaults: {skipMinor: "deny", major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}

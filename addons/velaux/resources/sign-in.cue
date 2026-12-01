package main

import (
	"encoding/yaml"
	"strconv"
	"strings"
)

signIn: [
	if param["sso"] != _|_ {"--sso=" + strconv.FormatBool(param["sso"])},
	if param["disablePasswordLogin"] != _|_ {"--disable-password-login=" + strconv.FormatBool(param["disablePasswordLogin"])},
	if param["publicURL"] != _|_ {"--public-url=" + param["publicURL"]},
	if param["dexServer"] != _|_ {"--dex-server=" + param["dexServer"]},
	if param["dexConfigSecret"] != _|_ {"--dex-config-secret=" + param["dexConfigSecret"]},
	if param["portalAllowedConnectors"] != _|_ {"--portal-allowed-connectors=" + strings.Join(param["portalAllowedConnectors"], ",")},
	if param["portalRequiredGroups"] != _|_ {"--portal-required-groups=" + strings.Join(param["portalRequiredGroups"], ",")},
	if param["initAdminSecret"] != _|_ {"--init-admin-secret=vela-system/" + param["initAdminSecret"]},
]

// The platform roles groups grant, the addon's alone: VelaUX's UI keeps its
// group mappings in another ConfigMap, so dropping platformRoles leaves them.
signInGroups: [{
	type: "k8s-objects"
	name: "velaux-sign-in-groups"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      platformRolesConfigMap
			namespace: "vela-system"
		}
		data: platformRoles: yaml.Marshal(*param["platformRoles"] | {})
	}]
}]

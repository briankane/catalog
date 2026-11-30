package main

import (
	"encoding/yaml"
	"strconv"
	"strings"
)

signIn: [
	if parameter["sso"] != _|_ {"--sso=" + strconv.FormatBool(parameter["sso"])},
	if parameter["disablePasswordLogin"] != _|_ {"--disable-password-login=" + strconv.FormatBool(parameter["disablePasswordLogin"])},
	if parameter["publicURL"] != _|_ {"--public-url=" + parameter["publicURL"]},
	if parameter["portalAllowedConnectors"] != _|_ {"--portal-allowed-connectors=" + strings.Join(parameter["portalAllowedConnectors"], ",")},
	if parameter["portalRequiredGroups"] != _|_ {"--portal-required-groups=" + strings.Join(parameter["portalRequiredGroups"], ",")},
	if parameter["initAdminSecret"] != _|_ {"--init-admin-secret=vela-system/" + parameter["initAdminSecret"]},
	"--rbac-configmap=" + rbacConfigMap,
]

// rbacConfigMap holds this server's group mappings and the platform roles
// groups grant, named apart from the other VelaUX addon's.
rbacConfigMap: "velaux-rbac-cm"

// The addon owns only the platformRoles key; VelaUX's UI writes the groups key
// of the same ConfigMap, which a three-way apply leaves in place.
signInGroups: *[] | [...{...}]
if parameter["platformRoles"] != _|_ {
	signInGroups: [{
		type: "k8s-objects"
		name: "velaux-sign-in-groups"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {
				name:      rbacConfigMap
				namespace: "vela-system"
			}
			data: platformRoles: yaml.Marshal(parameter["platformRoles"])
		}]
	}]
}

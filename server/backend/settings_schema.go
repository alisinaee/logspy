package main

// The names of the device's texts, from a copy of the generated settings schema.

import (
	_ "embed"
	"encoding/json"
	"fmt"
	"regexp"
)

//go:embed settings-schema.json
var settingsSchema []byte

// stringDefaults maps every text name to its English default. While the schema
// lists none, any name shaped like one is accepted.
var stringDefaults = parseStringDefaults(settingsSchema)

var textNameRe = regexp.MustCompile(`^[a-z][A-Za-z0-9]{0,63}$`)

func parseStringDefaults(schema []byte) map[string]string {
	var in struct {
		StringDefaults map[string]string `json:"stringDefaults"`
	}
	// The embedded file is checked by a test; a bad one only loosens the check.
	_ = json.Unmarshal(schema, &in)
	return in.StringDefaults
}

// checkTextNames reports a text override that no device would use. Stored files
// are not checked, so that a name removed later does not break them.
func checkTextNames(global RemoteSettingsData, projects map[string]RemoteSettingsData) error {
	check := func(path string, overrides map[string]string) error {
		for _, name := range sortedKeys(overrides) {
			_, known := stringDefaults[name]
			if len(stringDefaults) == 0 {
				known = textNameRe.MatchString(name)
			}
			if !known {
				return fmt.Errorf("%sstrings.overrides: unknown text %q", path, name)
			}
		}
		return nil
	}
	if err := check("", global.Strings.Overrides); err != nil {
		return err
	}
	for _, name := range sortedKeys(projects) {
		if err := check("projects."+name+".", projects[name].Strings.Overrides); err != nil {
			return err
		}
	}
	return nil
}

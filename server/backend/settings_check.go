package main

// Checks a save must pass that a stored file does not have to: the exact shape
// of the request, and the caps of the merged settings a device receives.

import (
	"encoding/json"
	"fmt"
	"reflect"
	"sort"
	"strings"
)

// limitError marks settings that are too large for a device once merged.
type limitError string

func (e limitError) Error() string { return string(e) }

func sortedKeys[V any](m map[string]V) []string {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	return keys
}

// A device keeps only so many entries of each list and map, and it receives the
// global and project values joined, so the join must fit.
func checkJoinedLimits(global RemoteSettingsData, projects map[string]RemoteSettingsData) error {
	for _, name := range sortedKeys(projects) {
		m := mergeSettings(global, projects[name])
		for _, c := range []struct {
			key        string
			count, max int
		}{
			{"privacy.headers", len(m.Privacy.Headers), maxPolicyNames},
			{"privacy.keys", len(m.Privacy.Keys), maxPolicyNames},
			{"privacy.urlLimits", len(m.Privacy.URLLimits), maxURLLimits},
			{"capture.ignoreUrls", len(m.Capture.IgnoreURLs), maxIgnoreURLs},
			{"strings.overrides", len(m.Strings.Overrides), maxStringOverrides},
			{"strings.terms", len(m.Strings.Terms), maxStringTerms},
		} {
			if c.count > c.max {
				return limitError(fmt.Sprintf("projects.%s.%s: global and project together have more than %d entries", name, c.key, c.max))
			}
		}
	}
	return nil
}

// checkFields refuses a key that the type does not have, so that a misspelled
// setting is reported instead of becoming null.
func checkFields(path string, raw json.RawMessage, t reflect.Type) error {
	switch t.Kind() {
	case reflect.Pointer:
		return checkFields(path, raw, t.Elem())
	case reflect.Struct:
	case reflect.Map:
		if t.Elem().Kind() != reflect.Struct {
			return nil
		}
	default:
		return nil
	}
	var object map[string]json.RawMessage
	if err := json.Unmarshal(raw, &object); err != nil {
		return fmt.Errorf("%s must be an object", path)
	}
	for _, key := range sortedKeys(object) {
		child := strings.TrimPrefix(path+"."+key, ".")
		var next reflect.Type
		if t.Kind() == reflect.Map {
			next = t.Elem()
		} else {
			for i := 0; i < t.NumField(); i++ {
				if t.Field(i).Tag.Get("json") == key {
					next = t.Field(i).Type
				}
			}
		}
		if next == nil {
			return fmt.Errorf("unknown field %s", child)
		}
		if err := checkFields(child, object[key], next); err != nil {
			return err
		}
	}
	return nil
}

// checkSaveShape wants every group of the global settings and a projects map.
// A project override may leave a group out, which means it overrides nothing.
func checkSaveShape(body []byte) error {
	if err := checkFields("", body, reflect.TypeOf(settingsInput{})); err != nil {
		return err
	}
	var in struct {
		Settings map[string]json.RawMessage `json:"settings"`
		Projects map[string]json.RawMessage `json:"projects"`
	}
	if err := json.Unmarshal(body, &in); err != nil {
		return err
	}
	groups := reflect.TypeOf(RemoteSettingsData{})
	for i := 0; i < groups.NumField(); i++ {
		group := groups.Field(i).Tag.Get("json")
		// reports is newer than the other groups; save keeps the stored one.
		if raw, ok := in.Settings[group]; group != "reports" && (!ok || string(raw) == "null") {
			return fmt.Errorf("settings.%s is required", group)
		}
	}
	if in.Projects == nil {
		return fmt.Errorf("projects is required")
	}
	return nil
}

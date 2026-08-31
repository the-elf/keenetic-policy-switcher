package keenetic

import (
	"encoding/json"
	"testing"
)

func TestSetNameCommands(t *testing.T) {
	cmds := setNameCommands("A4:C3:65:12:34:8F", "Ilya's Phone")
	raw, err := json.Marshal(cmds)
	if err != nil {
		t.Fatal(err)
	}

	var decoded []map[string]interface{}
	if err := json.Unmarshal(raw, &decoded); err != nil {
		t.Fatal(err)
	}
	if len(decoded) != 2 {
		t.Fatalf("expected 2 commands (write + save), got %d", len(decoded))
	}

	host := dig(t, decoded[0], "known", "host")
	if host["mac"] != "a4:c3:65:12:34:8f" {
		t.Errorf("mac not normalized: %v", host["mac"])
	}
	if host["name"] != "Ilya's Phone" {
		t.Errorf("name = %v, expected \"Ilya's Phone\"", host["name"])
	}

	save := dig(t, decoded[1], "system", "configuration", "save")
	if save == nil {
		t.Error("second command should be system/configuration/save")
	}
}

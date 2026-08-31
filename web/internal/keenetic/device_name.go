package keenetic

import (
	"context"
	"fmt"
	"strings"
)

// SetDeviceName renames the host identified by mac and persists the
// change, in a single batch request (name write + configuration save),
// mirroring SetPolicy/SetPermit.
//
// The name lives on a separate RCI object from policy/permit: "known.host",
// not "ip.hotspot.host" (which silently ignores a "name" key — confirmed
// live; see docs/api-notes.md §5a). The shape here was captured from the
// router's own admin UI, not guessed.
func (c *Client) SetDeviceName(ctx context.Context, mac, name string) error {
	if !validMAC(mac) {
		return fmt.Errorf("keenetic: invalid MAC address %q", mac)
	}
	name = strings.TrimSpace(name)
	if name == "" {
		return fmt.Errorf("keenetic: device name must not be empty")
	}
	body, err := c.postRCI(ctx, setNameCommands(mac, name))
	if err != nil {
		return err
	}
	return checkRCIErrors(body)
}

// setNameCommands builds the batch body for SetDeviceName: a known-host
// name write followed by a configuration save, in one request — same
// power-loss-safe shape as setPolicyCommands, but against "known.host"
// rather than "ip.hotspot.host" (see docs/api-notes.md §5a).
func setNameCommands(mac, name string) []map[string]interface{} {
	return []map[string]interface{}{
		{
			"known": map[string]interface{}{
				"host": map[string]interface{}{
					"mac":  normalizeMAC(mac),
					"name": name,
				},
			},
		},
		saveCommand(),
	}
}

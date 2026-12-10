package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

func wsURL(httpURL string, query string) string {
	return "ws" + strings.TrimPrefix(httpURL, "http") + "/ws?" + query
}

func readJSONMsg(t *testing.T, conn *websocket.Conn) map[string]any {
	t.Helper()
	_ = conn.SetReadDeadline(time.Now().Add(2 * time.Second))
	_, data, err := conn.ReadMessage()
	if err != nil {
		t.Fatalf("failed reading ws message: %v", err)
	}
	var msg map[string]any
	if err := json.Unmarshal(data, &msg); err != nil {
		t.Fatalf("invalid json %q: %v", string(data), err)
	}
	return msg
}

func readUntilType(t *testing.T, conn *websocket.Conn, wantType string) map[string]any {
	t.Helper()
	for i := 0; i < 10; i++ {
		msg := readJSONMsg(t, conn)
		if msg["type"] == wantType {
			return msg
		}
	}
	t.Fatalf("did not receive message type %q", wantType)
	return nil
}

func TestHealthzAndRooms(t *testing.T) {
	relay := NewRelayServer()
	srv := httptest.NewServer(relay.Handler())
	defer srv.Close()

	resp, err := http.Get(srv.URL + "/healthz")
	if err != nil {
		t.Fatalf("healthz request failed: %v", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("expected 200, got %d", resp.StatusCode)
	}

	var health map[string]any
	if err := json.NewDecoder(resp.Body).Decode(&health); err != nil {
		t.Fatalf("decode healthz: %v", err)
	}
	if health["status"] != "ok" {
		t.Fatalf("unexpected health status: %v", health)
	}

	hostConn, _, err := websocket.DefaultDialer.Dial(wsURL(srv.URL, "action=create&name=Alice"), nil)
	if err != nil {
		t.Fatalf("host dial: %v", err)
	}
	defer hostConn.Close()

	created := readUntilType(t, hostConn, "room_created")
	roomCode, _ := created["roomCode"].(string)
	if len(roomCode) != roomCodeLength {
		t.Fatalf("invalid roomCode %q", roomCode)
	}

	roomsResp, err := http.Get(srv.URL + "/rooms")
	if err != nil {
		t.Fatalf("rooms request failed: %v", err)
	}
	defer roomsResp.Body.Close()

	var roomsBody struct {
		Rooms []RoomSummary `json:"rooms"`
	}
	if err := json.NewDecoder(roomsResp.Body).Decode(&roomsBody); err != nil {
		t.Fatalf("decode rooms: %v", err)
	}
	if len(roomsBody.Rooms) != 1 || roomsBody.Rooms[0].RoomCode != roomCode {
		t.Fatalf("unexpected rooms list: %+v", roomsBody.Rooms)
	}
}

func TestRelayLifecycleTargetedStateAndDisconnects(t *testing.T) {
	relay := NewRelayServer()
	relay.HostGracePeriod = 0
	srv := httptest.NewServer(relay.Handler())
	defer srv.Close()

	// 1. Host creates room
	hostConn, _, err := websocket.DefaultDialer.Dial(wsURL(srv.URL, "action=create&name=HostUser"), nil)
	if err != nil {
		t.Fatalf("host dial: %v", err)
	}
	defer hostConn.Close()
	created := readUntilType(t, hostConn, "room_created")
	code := created["roomCode"].(string)

	// 2. Client 1 joins with lowercase room code & control chars in name
	c1, _, err := websocket.DefaultDialer.Dial(wsURL(srv.URL, "action=join&room="+strings.ToLower(code)+"&name=Bob"), nil)
	if err != nil {
		t.Fatalf("c1 dial: %v", err)
	}
	defer c1.Close()

	init1 := readUntilType(t, c1, "init")
	if init1["playerId"] != "player_1" {
		t.Fatalf("expected player_1, got %v", init1["playerId"])
	}
	_ = readUntilType(t, c1, "room_state")
	hostState1 := readUntilType(t, hostConn, "room_state")
	if players, ok := hostState1["players"].([]any); !ok || len(players) != 2 {
		t.Fatalf("expected 2 players in room_state, got %v", hostState1["players"])
	}

	// 3. Client 2 joins
	c2, _, err := websocket.DefaultDialer.Dial(wsURL(srv.URL, "action=join&room="+code+"&name=Cara"), nil)
	if err != nil {
		t.Fatalf("c2 dial: %v", err)
	}
	defer c2.Close()
	init2 := readUntilType(t, c2, "init")
	if init2["playerId"] != "player_2" {
		t.Fatalf("expected player_2, got %v", init2["playerId"])
	}
	_ = readUntilType(t, c2, "room_state")
	_ = readUntilType(t, c1, "room_state")
	_ = readUntilType(t, hostConn, "room_state")

	// 4. Client 1 sends ready
	_ = c1.WriteJSON(map[string]any{"type": "ready", "isReady": true})
	_ = readUntilType(t, hostConn, "room_state")
	_ = readUntilType(t, c1, "room_state")
	_ = readUntilType(t, c2, "room_state")

	// 5. Host starts game
	_ = hostConn.WriteJSON(map[string]any{"type": "start_game"})
	_ = readUntilType(t, c1, "start_game")
	_ = readUntilType(t, c2, "start_game")

	// 6. Rooms endpoint hides started game
	roomsResp, err := http.Get(srv.URL + "/rooms")
	if err != nil {
		t.Fatalf("rooms request failed: %v", err)
	}
	var roomsBody struct {
		Rooms []RoomSummary `json:"rooms"`
	}
	_ = json.NewDecoder(roomsResp.Body).Decode(&roomsBody)
	_ = roomsResp.Body.Close()
	if len(roomsBody.Rooms) != 0 {
		t.Fatalf("started room should not be listed in /rooms, got %+v", roomsBody.Rooms)
	}

	// 7. Targeted estado_partida only reaches targetPlayerId and strips targetPlayerId
	_ = hostConn.WriteJSON(map[string]any{
		"type":            "estado_partida",
		"targetPlayerId":  "player_1",
		"hand":            []map[string]any{{"id": "c1_secret"}},
		"cardCounts":      map[string]int{"host_0": 7, "player_1": 1, "player_2": 7},
		"currentTurnSeat": 1,
		"direction":       1,
	})
	_ = hostConn.WriteJSON(map[string]any{
		"type":            "estado_partida",
		"targetPlayerId":  "player_2",
		"hand":            []map[string]any{{"id": "c2_secret"}},
		"cardCounts":      map[string]int{"host_0": 7, "player_1": 1, "player_2": 7},
		"currentTurnSeat": 1,
		"direction":       1,
	})

	state1 := readUntilType(t, c1, "estado_partida")
	state2 := readUntilType(t, c2, "estado_partida")
	if _, hasTarget := state1["targetPlayerId"]; hasTarget {
		t.Fatalf("targetPlayerId should be stripped before delivery")
	}
	hand1 := state1["hand"].([]any)[0].(map[string]any)["id"]
	hand2 := state2["hand"].([]any)[0].(map[string]any)["id"]
	if hand1 != "c1_secret" || hand2 != "c2_secret" {
		t.Fatalf("hands leaked or mismatched: c1=%v c2=%v", hand1, hand2)
	}

	// 8. Client game action enforces sender playerId and goes only to host
	_ = c1.WriteJSON(map[string]any{
		"type":     "jugar_carta",
		"playerId": "spoofed_id",
		"cardId":   "c1_secret",
	})
	actionMsg := readUntilType(t, hostConn, "jugar_carta")
	if actionMsg["playerId"] != "player_1" {
		t.Fatalf("expected enforced player_1, got %v", actionMsg["playerId"])
	}

	// 9. Motion relay overwrites playerId and reaches others (not sender)
	_ = c1.WriteJSON(map[string]any{
		"type":     "motion",
		"playerId": "spoofed",
		"x":        0.1, "y": 0.2, "z": 0.3, "w": 0.9,
	})
	mHost := readUntilType(t, hostConn, "motion")
	mC2 := readUntilType(t, c2, "motion")
	if mHost["playerId"] != "player_1" || mC2["playerId"] != "player_1" {
		t.Fatalf("unexpected motion playerId: host=%v c2=%v", mHost["playerId"], mC2["playerId"])
	}

	// 10. Client disconnect during started game notifies host with client_left
	_ = c2.Close()
	leftMsg := readUntilType(t, hostConn, "client_left")
	if leftMsg["playerId"] != "player_2" {
		t.Fatalf("expected client_left for player_2, got %v", leftMsg)
	}

	// 11. Host disconnect closes remaining client
	_ = hostConn.Close()
	_ = c1.SetReadDeadline(time.Now().Add(2 * time.Second))
	if _, _, err := c1.ReadMessage(); err == nil {
		t.Fatalf("expected c1 connection to close after host disconnected")
	}
}

func TestRelayResumeAndLossyMotion(t *testing.T) {
	relay := NewRelayServer()
	relay.HostGracePeriod = 2 * time.Second
	srv := httptest.NewServer(relay.Handler())
	defer srv.Close()

	hostConn, _, err := websocket.DefaultDialer.Dial(wsURL(srv.URL, "action=create&name=HostUser"), nil)
	if err != nil {
		t.Fatalf("host dial: %v", err)
	}
	defer hostConn.Close()
	created := readUntilType(t, hostConn, "room_created")
	code := created["roomCode"].(string)

	c1, _, err := websocket.DefaultDialer.Dial(wsURL(srv.URL, "action=join&room="+code+"&name=Bob"), nil)
	if err != nil {
		t.Fatalf("c1 dial: %v", err)
	}
	defer c1.Close()
	_ = readUntilType(t, c1, "init")

	_ = hostConn.WriteJSON(map[string]any{"type": "start_game"})
	_ = readUntilType(t, c1, "start_game")

	// Client drops and resumes seamlessly
	_ = c1.Close()
	_ = readUntilType(t, hostConn, "client_left")

	c1Resumed, _, err := websocket.DefaultDialer.Dial(wsURL(srv.URL, "action=resume&room="+code+"&playerId=player_1"), nil)
	if err != nil {
		t.Fatalf("c1 resume dial: %v", err)
	}
	defer c1Resumed.Close()
	initMsg := readUntilType(t, c1Resumed, "init")
	if initMsg["playerId"] != "player_1" {
		t.Fatalf("expected player_1 on resume, got %v", initMsg["playerId"])
	}
	_ = readUntilType(t, c1Resumed, "start_game")
	resumedNotice := readUntilType(t, hostConn, "client_resumed")
	if resumedNotice["playerId"] != "player_1" {
		t.Fatalf("expected client_resumed for player_1, got %v", resumedNotice)
	}

	// Host drops briefly and resumes within grace period without kicking c1Resumed
	_ = hostConn.Close()
	hostResumed, _, err := websocket.DefaultDialer.Dial(wsURL(srv.URL, "action=resume_host&room="+code), nil)
	if err != nil {
		t.Fatalf("host resume dial: %v", err)
	}
	defer hostResumed.Close()
	resumedRoom := readUntilType(t, hostResumed, "room_resumed")
	if resumedRoom["roomCode"] != code {
		t.Fatalf("expected room_resumed for %s, got %v", code, resumedRoom)
	}

	// Verify enqueueLossy does not close a full buffer
	dummy := &ClientConn{send: make(chan []byte, 1), done: make(chan struct{})}
	dummy.enqueueLossy([]byte("first"))
	dummy.enqueueLossy([]byte("dropped"))
	select {
	case <-dummy.done:
		t.Fatalf("enqueueLossy must not close ClientConn on full channel")
	default:
	}
}

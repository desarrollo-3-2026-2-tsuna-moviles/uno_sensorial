package main

import (
	"crypto/rand"
	"encoding/json"
	"errors"
	"log"
	"math/big"
	"net/http"
	"os"
	"sort"
	"strings"
	"sync"
	"time"
	"unicode"

	"github.com/gorilla/websocket"
)

const (
	maxRooms               = 100
	maxMessageBytes        = 64 * 1024
	pingInterval           = 15 * time.Second
	pongWait               = 60 * time.Second
	writeWait              = 15 * time.Second
	defaultHostGracePeriod = 15 * time.Second
	roomCodeCharset        = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	roomCodeLength         = 6
	maxNameLength          = 20
	maxRoomNameLength      = 32
)

var clientGameActions = map[string]bool{
	"jugar_carta": true,
	"robar_carta": true,
	"cantar_uno":  true,
	"atrapar_uno": true,
	"salir":       true,
}

type Player struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	SeatIndex int    `json:"seatIndex"`
	IsReady   bool   `json:"isReady"`
	IsBot     bool   `json:"isBot"`
}

type ClientConn struct {
	id     string
	isHost bool
	conn   *websocket.Conn
	send   chan []byte
	done   chan struct{}
	once   sync.Once
}

func newClientConn(id string, isHost bool, conn *websocket.Conn) *ClientConn {
	c := &ClientConn{
		id:     id,
		isHost: isHost,
		conn:   conn,
		send:   make(chan []byte, 256),
		done:   make(chan struct{}),
	}
	go c.writeLoop()
	return c
}

// enqueueLossy drops transient high-frequency frames (e.g. motion/hand_reveal)
// when the buffer is full instead of killing the connection on a network stall.
func (c *ClientConn) enqueueLossy(msg []byte) {
	select {
	case <-c.done:
		return
	default:
	}
	select {
	case c.send <- msg:
	case <-c.done:
	default:
	}
}

func (c *ClientConn) enqueue(msg []byte) {
	select {
	case <-c.done:
		return
	default:
	}
	select {
	case c.send <- msg:
	case <-c.done:
	default:
		// Slow consumer; close to avoid unbounded memory growth on TB-7304X.
		c.close()
	}
}

func (c *ClientConn) close() {
	c.once.Do(func() {
		close(c.done)
		_ = c.conn.Close()
	})
}

func (c *ClientConn) writeLoop() {
	ticker := time.NewTicker(pingInterval)
	defer func() {
		ticker.Stop()
		c.close()
	}()

	for {
		select {
		case msg := <-c.send:
			_ = c.conn.SetWriteDeadline(time.Now().Add(writeWait))
			if err := c.conn.WriteMessage(websocket.TextMessage, msg); err != nil {
				return
			}
		case <-ticker.C:
			_ = c.conn.SetWriteDeadline(time.Now().Add(writeWait))
			if err := c.conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				return
			}
		case <-c.done:
			return
		}
	}
}

type Room struct {
	code             string
	name             string
	gameStarted      bool
	closedByHost     bool
	nextClientNumber int
	players          map[string]*Player
	conns            map[string]*ClientConn
	hostConn         *ClientConn
	hostGraceTimer   *time.Timer
}

func (r *Room) sortedPlayers() []*Player {
	list := make([]*Player, 0, len(r.players))
	for _, p := range r.players {
		cp := *p
		list = append(list, &cp)
	}
	sort.Slice(list, func(i, j int) bool {
		return list[i].SeatIndex < list[j].SeatIndex
	})
	return list
}

func (r *Room) nextFreeSeat() int {
	taken := make(map[int]bool, len(r.players))
	for _, p := range r.players {
		taken[p.SeatIndex] = true
	}
	seat := 1
	for taken[seat] {
		seat++
	}
	return seat
}

type RelayServer struct {
	mu              sync.Mutex
	rooms           map[string]*Room
	upgrader        websocket.Upgrader
	HostGracePeriod time.Duration
}

func NewRelayServer() *RelayServer {
	return &RelayServer{
		rooms:           make(map[string]*Room),
		HostGracePeriod: defaultHostGracePeriod,
		upgrader: websocket.Upgrader{
			ReadBufferSize:  4096,
			WriteBufferSize: 4096,
			CheckOrigin: func(r *http.Request) bool {
				return true
			},
		},
	}
}

func (s *RelayServer) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/", s.handleRoot)
	mux.HandleFunc("/healthz", s.handleHealthz)
	mux.HandleFunc("/rooms", s.handleRooms)
	mux.HandleFunc("/ws", s.handleWS)
	return mux
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Access-Control-Allow-Origin", "*")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func (s *RelayServer) stats() (roomCount int, playerCount int) {
	s.mu.Lock()
	defer s.mu.Unlock()
	roomCount = len(s.rooms)
	for _, r := range s.rooms {
		playerCount += len(r.conns)
	}
	return roomCount, playerCount
}

func (s *RelayServer) handleRoot(w http.ResponseWriter, r *http.Request) {
	if r.URL.Path != "/" {
		http.NotFound(w, r)
		return
	}
	rooms, players := s.stats()
	writeJSON(w, http.StatusOK, map[string]any{
		"service": "uno-sensorial-relay",
		"status":  "ok",
		"rooms":   rooms,
		"players": players,
	})
}

func (s *RelayServer) handleHealthz(w http.ResponseWriter, r *http.Request) {
	rooms, players := s.stats()
	writeJSON(w, http.StatusOK, map[string]any{
		"status":  "ok",
		"rooms":   rooms,
		"players": players,
	})
}

type RoomSummary struct {
	RoomCode    string `json:"roomCode"`
	RoomName    string `json:"roomName"`
	HostName    string `json:"hostName"`
	PlayerCount int    `json:"playerCount"`
}

func (s *RelayServer) handleRooms(w http.ResponseWriter, r *http.Request) {
	if r.Method == http.MethodOptions {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, OPTIONS")
		w.WriteHeader(http.StatusNoContent)
		return
	}

	s.mu.Lock()
	summaries := make([]RoomSummary, 0, len(s.rooms))
	for _, room := range s.rooms {
		if room.gameStarted {
			continue
		}
		hostName := "Anfitrión"
		if host, ok := room.players["host_0"]; ok && host.Name != "" {
			hostName = host.Name
		}
		summaries = append(summaries, RoomSummary{
			RoomCode:    room.code,
			RoomName:    room.name,
			HostName:    hostName,
			PlayerCount: len(room.players),
		})
	}
	s.mu.Unlock()

	sort.Slice(summaries, func(i, j int) bool {
		return summaries[i].RoomCode < summaries[j].RoomCode
	})

	writeJSON(w, http.StatusOK, map[string]any{
		"rooms": summaries,
	})
}

func sanitizeText(raw string, fallback string, maxLen int) string {
	var b strings.Builder
	for _, r := range raw {
		if unicode.IsControl(r) {
			continue
		}
		b.WriteRune(r)
	}
	cleaned := strings.TrimSpace(b.String())
	if cleaned == "" {
		return fallback
	}
	runes := []rune(cleaned)
	if len(runes) > maxLen {
		return string(runes[:maxLen])
	}
	return cleaned
}

func isValidRoomCode(code string) bool {
	if len(code) != roomCodeLength {
		return false
	}
	for i := 0; i < len(code); i++ {
		if !strings.ContainsRune(roomCodeCharset, rune(code[i])) {
			return false
		}
	}
	return true
}

func generateRoomCodeLocked(existing map[string]*Room) (string, error) {
	maxIdx := big.NewInt(int64(len(roomCodeCharset)))
	for attempt := 0; attempt < 32; attempt++ {
		var b strings.Builder
		b.Grow(roomCodeLength)
		for i := 0; i < roomCodeLength; i++ {
			n, err := rand.Int(rand.Reader, maxIdx)
			if err != nil {
				return "", err
			}
			b.WriteByte(roomCodeCharset[n.Int64()])
		}
		code := b.String()
		if _, taken := existing[code]; !taken {
			return code, nil
		}
	}
	return "", errors.New("could not allocate unique room code")
}

func sendWSErrorAndClose(conn *websocket.Conn, message string) {
	payload, _ := json.Marshal(map[string]any{
		"type":    "error",
		"message": message,
	})
	_ = conn.SetWriteDeadline(time.Now().Add(writeWait))
	_ = conn.WriteMessage(websocket.TextMessage, payload)
	_ = conn.WriteControl(
		websocket.CloseMessage,
		websocket.FormatCloseMessage(websocket.ClosePolicyViolation, message),
		time.Now().Add(writeWait),
	)
	_ = conn.Close()
}

func (s *RelayServer) handleWS(w http.ResponseWriter, r *http.Request) {
	conn, err := s.upgrader.Upgrade(w, r, nil)
	if err != nil {
		return
	}

	conn.SetReadLimit(maxMessageBytes)
	_ = conn.SetReadDeadline(time.Now().Add(pongWait))
	conn.SetPongHandler(func(string) error {
		_ = conn.SetReadDeadline(time.Now().Add(pongWait))
		return nil
	})

	q := r.URL.Query()
	action := strings.ToLower(strings.TrimSpace(q.Get("action")))

	switch action {
	case "create":
		s.handleCreateWS(conn, q.Get("name"), q.Get("roomName"), q.Get("roomCode"))
	case "join":
		s.handleJoinWS(conn, q.Get("room"), q.Get("name"))
	case "resume":
		s.handleResumeClientWS(conn, q.Get("room"), q.Get("playerId"))
	case "resume_host":
		s.handleResumeHostWS(conn, q.Get("room"))
	default:
		sendWSErrorAndClose(conn, "Acción WebSocket inválida (usa create, join, resume o resume_host)")
	}
}

func (s *RelayServer) handleCreateWS(conn *websocket.Conn, rawName, rawRoomName, rawRequestedCode string) {
	hostName := sanitizeText(rawName, "Anfitrión", maxNameLength)
	defaultRoomName := sanitizeText("Sala de "+hostName, "Sala UNO", maxRoomNameLength)
	roomName := sanitizeText(rawRoomName, defaultRoomName, maxRoomNameLength)
	requestedCode := strings.ToUpper(strings.TrimSpace(rawRequestedCode))

	s.mu.Lock()
	if len(s.rooms) >= maxRooms {
		s.mu.Unlock()
		sendWSErrorAndClose(conn, "Servidor lleno, intenta más tarde")
		return
	}

	var code string
	if requestedCode != "" && isValidRoomCode(requestedCode) {
		if _, exists := s.rooms[requestedCode]; !exists {
			code = requestedCode
		}
	}
	if code == "" {
		var err error
		code, err = generateRoomCodeLocked(s.rooms)
		if err != nil {
			s.mu.Unlock()
			sendWSErrorAndClose(conn, "No se pudo crear código de sala")
			return
		}
	}

	hostPlayer := &Player{
		ID:        "host_0",
		Name:      hostName,
		SeatIndex: 0,
		IsReady:   true,
	}
	client := newClientConn("host_0", true, conn)
	room := &Room{
		code:             code,
		name:             roomName,
		nextClientNumber: 1,
		players: map[string]*Player{
			"host_0": hostPlayer,
		},
		conns: map[string]*ClientConn{
			"host_0": client,
		},
		hostConn: client,
	}
	s.rooms[code] = room
	createdPayload, _ := json.Marshal(map[string]any{
		"type":      "room_created",
		"roomCode":  code,
		"roomName":  roomName,
		"playerId":  "host_0",
		"seatIndex": 0,
		"players":   room.sortedPlayers(),
	})
	s.mu.Unlock()

	client.enqueue(createdPayload)
	s.readLoop(room, client)
}

func (s *RelayServer) handleJoinWS(conn *websocket.Conn, rawRoomCode, rawName string) {
	code := strings.ToUpper(strings.TrimSpace(rawRoomCode))
	if code == "" {
		sendWSErrorAndClose(conn, "Código de sala requerido")
		return
	}
	playerName := sanitizeText(rawName, "", maxNameLength)

	s.mu.Lock()
	room, exists := s.rooms[code]
	if !exists {
		s.mu.Unlock()
		sendWSErrorAndClose(conn, "Sala no encontrada")
		return
	}
	if room.gameStarted {
		s.mu.Unlock()
		sendWSErrorAndClose(conn, "La partida ya comenzó")
		return
	}

	seatIndex := room.nextFreeSeat()
	clientID := "player_" + itoa(room.nextClientNumber)
	room.nextClientNumber++

	if playerName == "" {
		playerName = "Jugador " + itoa(seatIndex+1)
	}
	player := &Player{
		ID:        clientID,
		Name:      playerName,
		SeatIndex: seatIndex,
		IsReady:   false,
	}
	client := newClientConn(clientID, false, conn)
	room.players[clientID] = player
	room.conns[clientID] = client

	playersList := room.sortedPlayers()
	initPayload, _ := json.Marshal(map[string]any{
		"type":      "init",
		"playerId":  clientID,
		"seatIndex": seatIndex,
		"players":   playersList,
	})
	roomStatePayload, _ := json.Marshal(map[string]any{
		"type":    "room_state",
		"players": playersList,
	})
	connsCopy := make([]*ClientConn, 0, len(room.conns))
	for _, c := range room.conns {
		connsCopy = append(connsCopy, c)
	}
	s.mu.Unlock()

	client.enqueue(initPayload)
	for _, c := range connsCopy {
		c.enqueue(roomStatePayload)
	}

	s.readLoop(room, client)
}

func (s *RelayServer) handleResumeClientWS(conn *websocket.Conn, rawRoomCode, rawPlayerID string) {
	code := strings.ToUpper(strings.TrimSpace(rawRoomCode))
	playerID := strings.TrimSpace(rawPlayerID)
	if code == "" || playerID == "" || playerID == "host_0" {
		sendWSErrorAndClose(conn, "Datos de reanudación inválidos")
		return
	}

	s.mu.Lock()
	room, exists := s.rooms[code]
	if !exists {
		s.mu.Unlock()
		sendWSErrorAndClose(conn, "Sala no encontrada")
		return
	}
	player, hasPlayer := room.players[playerID]
	if !hasPlayer {
		s.mu.Unlock()
		sendWSErrorAndClose(conn, "Jugador no encontrado en la sala")
		return
	}

	oldConn := room.conns[playerID]
	client := newClientConn(playerID, false, conn)
	room.conns[playerID] = client
	player.IsBot = false
	playersList := room.sortedPlayers()
	gameStarted := room.gameStarted
	host := room.hostConn

	initPayload, _ := json.Marshal(map[string]any{
		"type":      "init",
		"playerId":  playerID,
		"seatIndex": player.SeatIndex,
		"players":   playersList,
	})
	roomStatePayload, _ := json.Marshal(map[string]any{
		"type":    "room_state",
		"players": playersList,
	})
	connsCopy := s.clientConnsLocked(room, "")
	s.mu.Unlock()

	if oldConn != nil {
		oldConn.close()
	}
	client.enqueue(initPayload)
	if gameStarted {
		startPayload, _ := json.Marshal(map[string]any{"type": "start_game"})
		client.enqueue(startPayload)
	}
	for _, c := range connsCopy {
		c.enqueue(roomStatePayload)
	}
	if host != nil {
		resumedPayload, _ := json.Marshal(map[string]any{
			"type":     "client_resumed",
			"playerId": playerID,
		})
		host.enqueue(resumedPayload)
	}

	s.readLoop(room, client)
}

func (s *RelayServer) handleResumeHostWS(conn *websocket.Conn, rawRoomCode string) {
	code := strings.ToUpper(strings.TrimSpace(rawRoomCode))
	if code == "" {
		sendWSErrorAndClose(conn, "Código de sala requerido")
		return
	}

	s.mu.Lock()
	room, exists := s.rooms[code]
	if !exists {
		s.mu.Unlock()
		sendWSErrorAndClose(conn, "Sala no encontrada")
		return
	}
	if room.hostConn != nil {
		s.mu.Unlock()
		sendWSErrorAndClose(conn, "El anfitrión sigue conectado")
		return
	}
	if room.hostGraceTimer != nil {
		room.hostGraceTimer.Stop()
		room.hostGraceTimer = nil
	}

	client := newClientConn("host_0", true, conn)
	room.hostConn = client
	room.conns["host_0"] = client
	resumedPayload, _ := json.Marshal(map[string]any{
		"type":        "room_resumed",
		"roomCode":    code,
		"gameStarted": room.gameStarted,
		"players":     room.sortedPlayers(),
	})
	s.mu.Unlock()

	client.enqueue(resumedPayload)
	s.readLoop(room, client)
}

func itoa(n int) string {
	if n == 0 {
		return "0"
	}
	var digits [20]byte
	i := len(digits)
	neg := n < 0
	if neg {
		n = -n
	}
	for n > 0 {
		i--
		digits[i] = byte('0' + n%10)
		n /= 10
	}
	if neg {
		i--
		digits[i] = '-'
	}
	return string(digits[i:])
}

func (s *RelayServer) readLoop(room *Room, client *ClientConn) {
	defer s.handleDisconnect(room, client)

	for {
		_, data, err := client.conn.ReadMessage()
		if err != nil {
			return
		}
		_ = client.conn.SetReadDeadline(time.Now().Add(pongWait))

		var msg map[string]any
		if err := json.Unmarshal(data, &msg); err != nil {
			continue
		}
		msgType, _ := msg["type"].(string)
		if msgType == "" {
			continue
		}

		if client.isHost {
			s.handleHostMessage(room, msgType, msg)
		} else {
			s.handleClientMessage(room, client.id, msgType, msg)
		}
	}
}

func (s *RelayServer) handleHostMessage(room *Room, msgType string, msg map[string]any) {
	s.mu.Lock()
	if s.rooms[room.code] != room {
		s.mu.Unlock()
		return
	}

	switch msgType {
	case "start_game":
		room.gameStarted = true
		payload, _ := json.Marshal(map[string]any{"type": "start_game"})
		targets := s.clientConnsLocked(room, "host_0")
		s.mu.Unlock()
		for _, c := range targets {
			c.enqueue(payload)
		}

	case "estado_partida":
		if targetID, ok := msg["targetPlayerId"].(string); ok && targetID != "" {
			delete(msg, "targetPlayerId")
			targetConn := room.conns[targetID]
			s.mu.Unlock()
			if targetConn != nil {
				if payload, err := json.Marshal(msg); err == nil {
					targetConn.enqueue(payload)
				}
			}
			return
		}
		targets := s.clientConnsLocked(room, "host_0")
		s.mu.Unlock()
		if payload, err := json.Marshal(msg); err == nil {
			for _, c := range targets {
				c.enqueue(payload)
			}
		}

	case "room_state", "jugador_desconectado":
		targets := s.clientConnsLocked(room, "host_0")
		s.mu.Unlock()
		if payload, err := json.Marshal(msg); err == nil {
			for _, c := range targets {
				c.enqueue(payload)
			}
		}

	case "motion", "hand_reveal":
		msg["playerId"] = "host_0"
		targets := s.clientConnsLocked(room, "host_0")
		s.mu.Unlock()
		if payload, err := json.Marshal(msg); err == nil {
			for _, c := range targets {
				c.enqueueLossy(payload)
			}
		}

	case "room_closed":
		room.closedByHost = true
		if room.hostGraceTimer != nil {
			room.hostGraceTimer.Stop()
			room.hostGraceTimer = nil
		}
		delete(s.rooms, room.code)
		targets := s.clientConnsLocked(room, "host_0")
		s.mu.Unlock()
		closedPayload, _ := json.Marshal(map[string]any{"type": "room_closed"})
		for _, c := range targets {
			c.enqueue(closedPayload)
			c.close()
		}

	case "ready":
		if rawReady, ok := msg["isReady"].(bool); ok {
			if host, ok := room.players["host_0"]; ok {
				host.IsReady = rawReady
			}
		}
		payload, _ := json.Marshal(map[string]any{
			"type":    "room_state",
			"players": room.sortedPlayers(),
		})
		targets := s.clientConnsLocked(room, "")
		s.mu.Unlock()
		for _, c := range targets {
			c.enqueue(payload)
		}

	default:
		s.mu.Unlock()
	}
}

func (s *RelayServer) handleClientMessage(room *Room, clientID, msgType string, msg map[string]any) {
	s.mu.Lock()
	if s.rooms[room.code] != room {
		s.mu.Unlock()
		return
	}

	switch msgType {
	case "join":
		rawName, _ := msg["name"].(string)
		name := sanitizeText(rawName, "", maxNameLength)
		if name == "" {
			s.mu.Unlock()
			return
		}
		if p, ok := room.players[clientID]; ok {
			p.Name = name
		}
		payload, _ := json.Marshal(map[string]any{
			"type":    "room_state",
			"players": room.sortedPlayers(),
		})
		targets := s.clientConnsLocked(room, "")
		s.mu.Unlock()
		for _, c := range targets {
			c.enqueue(payload)
		}

	case "ready":
		rawReady, ok := msg["isReady"].(bool)
		if !ok {
			s.mu.Unlock()
			return
		}
		if p, exists := room.players[clientID]; exists {
			p.IsReady = rawReady
		}
		payload, _ := json.Marshal(map[string]any{
			"type":    "room_state",
			"players": room.sortedPlayers(),
		})
		targets := s.clientConnsLocked(room, "")
		s.mu.Unlock()
		for _, c := range targets {
			c.enqueue(payload)
		}

	case "motion", "hand_reveal":
		msg["playerId"] = clientID
		targets := s.clientConnsLocked(room, clientID)
		s.mu.Unlock()
		if payload, err := json.Marshal(msg); err == nil {
			for _, c := range targets {
				c.enqueueLossy(payload)
			}
		}

	default:
		if clientGameActions[msgType] {
			msg["playerId"] = clientID
			host := room.hostConn
			s.mu.Unlock()
			if host != nil {
				if payload, err := json.Marshal(msg); err == nil {
					host.enqueue(payload)
				}
			}
			return
		}
		s.mu.Unlock()
	}
}

func (s *RelayServer) clientConnsLocked(room *Room, excludeID string) []*ClientConn {
	targets := make([]*ClientConn, 0, len(room.conns))
	for id, c := range room.conns {
		if id == excludeID {
			continue
		}
		targets = append(targets, c)
	}
	return targets
}

func (s *RelayServer) handleDisconnect(room *Room, client *ClientConn) {
	client.close()

	s.mu.Lock()
	if s.rooms[room.code] != room {
		s.mu.Unlock()
		return
	}

	if client.isHost {
		if room.hostConn != client {
			s.mu.Unlock()
			return
		}
		room.hostConn = nil
		delete(room.conns, client.id)
		if room.closedByHost || s.HostGracePeriod <= 0 {
			delete(s.rooms, room.code)
			toClose := s.clientConnsLocked(room, "")
			s.mu.Unlock()
			for _, c := range toClose {
				c.close()
			}
			return
		}

		if room.hostGraceTimer != nil {
			room.hostGraceTimer.Stop()
		}
		roomCode := room.code
		room.hostGraceTimer = time.AfterFunc(s.HostGracePeriod, func() {
			s.mu.Lock()
			r, ok := s.rooms[roomCode]
			if !ok || r != room || r.hostConn != nil {
				s.mu.Unlock()
				return
			}
			delete(s.rooms, roomCode)
			toClose := s.clientConnsLocked(r, "")
			s.mu.Unlock()
			for _, c := range toClose {
				c.close()
			}
		})
		s.mu.Unlock()
		return
	}

	if room.conns[client.id] != client {
		s.mu.Unlock()
		return
	}
	delete(room.conns, client.id)
	player, hasPlayer := room.players[client.id]
	if !hasPlayer {
		s.mu.Unlock()
		return
	}

	if !room.gameStarted {
		playerName := player.Name
		delete(room.players, client.id)
		roomStatePayload, _ := json.Marshal(map[string]any{
			"type":    "room_state",
			"players": room.sortedPlayers(),
		})
		leftPayload, _ := json.Marshal(map[string]any{
			"type":          "jugador_desconectado",
			"playerId":      client.id,
			"name":          playerName,
			"replacedByBot": false,
		})
		targets := s.clientConnsLocked(room, "")
		s.mu.Unlock()
		for _, c := range targets {
			c.enqueue(roomStatePayload)
			c.enqueue(leftPayload)
		}
		return
	}

	player.IsBot = true
	host := room.hostConn
	s.mu.Unlock()

	if host != nil {
		payload, _ := json.Marshal(map[string]any{
			"type":     "client_left",
			"playerId": client.id,
		})
		host.enqueue(payload)
	}
}

func main() {
	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = "8080"
	}
	addr := "0.0.0.0:" + port
	relay := NewRelayServer()

	srv := &http.Server{
		Addr:              addr,
		Handler:           relay.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
	}

	log.Printf("UNO Sensorial relay server listening on %s", addr)
	if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("server error: %v", err)
	}
}

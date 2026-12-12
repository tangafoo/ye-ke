package main

import (
	"byakugan/internal/store"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"time"
)

// Friend ACTIONS
func (s *yekeServer) handleFriendAccept(w http.ResponseWriter, r *http.Request) {
	me, registered := s.registered(r)
	if me == "" {
		http.Error(w, "no user found - are you sure you're logged on?", http.StatusUnauthorized)
		return
	}
	if !registered {
		http.Error(w, "link an account to add friends", http.StatusForbidden)
		return
	}

	friendID, err := s.store.AcceptFriend(r.Context(), me, r.PathValue("id"))
	switch {
	case errors.Is(err, store.ErrNoNewFriendFound):
		http.Error(w, err.Error(), http.StatusNotFound)
		return
	case errors.Is(err, store.ErrNotRegistered):
		http.Error(w, err.Error(), http.StatusForbidden)
		return
	case errors.Is(err, store.ErrImpostor):
		http.Error(w, err.Error(), http.StatusNotFound)
		return
	case errors.Is(err, store.ErrFriendReqExpired):
		http.Error(w, err.Error(), http.StatusConflict)
		return
	case errors.Is(err, store.ErrReqDecided):
		http.Error(w, err.Error(), http.StatusConflict)
		return
	case err != nil:
		log.Printf("%v", err)
		http.Error(w, "could not save right now", http.StatusServiceUnavailable)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]any{
		"friends":   friendID != "",
		"friend_id": friendID,
	})
}

func (s *yekeServer) handleFriendDecline(w http.ResponseWriter, r *http.Request) {
	me, registered := s.registered(r)
	if me == "" {
		http.Error(w, "no user found - are you sure you're logged on?", http.StatusUnauthorized)
		return
	}
	if !registered {
		http.Error(w, "link an account to add friends", http.StatusForbidden)
		return
	}

	err := s.store.DeclineFriend(r.Context(), me, r.PathValue("id"))
	switch {
	case errors.Is(err, store.ErrNoNewFriendFound):
		http.Error(w, err.Error(), http.StatusNotFound)
		return
	case errors.Is(err, store.ErrNotRegistered):
		http.Error(w, err.Error(), http.StatusForbidden)
		return
	case errors.Is(err, store.ErrImpostor):
		http.Error(w, err.Error(), http.StatusNotFound)
		return
	case errors.Is(err, store.ErrFriendReqExpired):
		http.Error(w, err.Error(), http.StatusConflict)
		return
	case errors.Is(err, store.ErrReqDecided):
		http.Error(w, err.Error(), http.StatusConflict)
		return
	case err != nil:
		log.Printf("%v", err)
		http.Error(w, "could not save right now", http.StatusServiceUnavailable)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]bool{"declined": true})
}

func (s *yekeServer) handleFriendDismiss(w http.ResponseWriter, r *http.Request) {
	me, ok := s.userHasSession(w, r)
	if !ok {
		return
	}
	err := s.store.DismissFriend(r.Context(), me, r.PathValue("id"))
	switch {
	case errors.Is(err, store.ErrNoNewFriendFound):
		http.Error(w, "no such request", http.StatusNotFound)
		return
	case err != nil:
		log.Printf("%v", err)
		http.Error(w, "could not save right now", http.StatusServiceUnavailable)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]bool{"dismissed": true})
}

// GET all friends list
type friendRequestItem struct {
	ID            string         `json:"id"`
	Other         friendUserItem `json:"other"`
	OtherAccepted bool           `json:"other_accepted"`
	Area          string         `json:"area"`
	Status        string         `json:"status"`
	DistanceM     float64        `json:"distance_m"`
	MatchCount    int            `json:"match_count"`
	CreatedAt     time.Time      `json:"created_at"`
	ExpiresAt     time.Time      `json:"expires_at"`
}

type friendUserItem struct {
	UserID    string `json:"user_id"`
	Handle    string `json:"handle"`
	AvatarURL string `json:"avatar_url"`
}

func (s *yekeServer) handleFriendRequests(w http.ResponseWriter, r *http.Request) {
	me, registered := s.registered(r)
	if me == "" {
		http.Error(w, "no user found - are you sure you're logged on?", http.StatusUnauthorized)
		return
	}

	requests := []friendRequestItem{}
	if registered {
		list, err := s.store.PendingFriends(r.Context(), me)

		if err != nil {
			log.Printf("%v", err)
			http.Error(w, "could not load friend requests", http.StatusServiceUnavailable)
			return
		}

		for _, f := range list {
			requests = append(requests, friendRequestItem{
				ID: f.ID,
				Other: friendUserItem{
					UserID:    f.Other.UserID,
					Handle:    f.Other.Handle,
					AvatarURL: f.Other.AvatarURL,
				},
				OtherAccepted: f.OtherAccepted,
				Status:        string(f.Status),
				Area:          f.Area,
				DistanceM:     f.DistanceM,
				MatchCount:    f.MatchCount,
				CreatedAt:     f.CreatedAt,
				ExpiresAt:     f.ExpiresAt,
			})
		}
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string][]friendRequestItem{"requests": requests})
}

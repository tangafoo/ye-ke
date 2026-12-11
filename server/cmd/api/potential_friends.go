package main

import (
	"byakugan/internal/store"
	"encoding/json"
	"errors"
	"log"
	"net/http"
)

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
	case errors.Is(err, store.ErrImposter):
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
	case errors.Is(err, store.ErrImposter):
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

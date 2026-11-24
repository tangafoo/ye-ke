package main

import (
	"encoding/base64"
	"fmt"
	"strings"
	"testing"

	"golang.org/x/crypto/argon2"
)

// The whole account recovery story is "there is none": only this hash is
// stored, so a verify that says yes when it shouldn't costs someone's account.
func TestPasswordRoundTrip(t *testing.T) {
	hash, err := hashPassword("correct horse battery staple")
	if err != nil {
		t.Fatalf("hashPassword: %v", err)
	}

	if !strings.HasPrefix(hash, "$argon2id$v=") {
		t.Errorf("hash %q is not an argon2id PHC string", hash)
	}
	if strings.Contains(hash, "correct horse") {
		t.Error("plaintext leaked into the hash")
	}
	if !verifyPassword("correct horse battery staple", hash) {
		t.Error("correct password rejected")
	}
	if verifyPassword("correct horse battery stapl", hash) {
		t.Error("near-miss password accepted")
	}
	if verifyPassword("", hash) {
		t.Error("empty password accepted")
	}
}

// A shared salt would let one cracking run cover every account.
func TestPasswordSaltIsRandom(t *testing.T) {
	a, err := hashPassword("same password")
	if err != nil {
		t.Fatal(err)
	}
	b, err := hashPassword("same password")
	if err != nil {
		t.Fatal(err)
	}

	if a == b {
		t.Fatal("two hashes of the same password are identical - salt is not random")
	}
	if !verifyPassword("same password", a) || !verifyPassword("same password", b) {
		t.Error("one of two salts failed to verify")
	}
}

func TestPasswordEmptyIsUsable(t *testing.T) {
	hash, err := hashPassword("")
	if err != nil {
		t.Fatalf("hashPassword: %v", err)
	}
	if !verifyPassword("", hash) {
		t.Error("empty password hashed but did not verify")
	}
	if verifyPassword("not empty", hash) {
		t.Error("different password accepted against empty-password hash")
	}
}

// Stored hashes come from a DB that anyone might have written to. Everything
// malformed must be a clean "no", never a panic and never a "yes".
func TestVerifyPasswordRejectsMalformed(t *testing.T) {
	salt := base64.RawStdEncoding.EncodeToString([]byte("0123456789abcdef"))
	key := base64.RawStdEncoding.EncodeToString(make([]byte, 32))

	cases := []struct {
		name string
		hash string
	}{
		{"empty", ""},
		{"no separators", "notahash"},
		{"too few parts", "$argon2id$v=19$m=65536,t=3,p=2$" + salt},
		{"too many parts", "$argon2id$v=19$m=65536,t=3,p=2$" + salt + "$" + key + "$x"},
		{"wrong algorithm", "$argon2i$v=19$m=65536,t=3,p=2$" + salt + "$" + key},
		{"unreadable params", "$argon2id$v=19$m=x,t=3,p=2$" + salt + "$" + key},
		{"missing params", "$argon2id$v=19$$" + salt + "$" + key},
		{"zero memory", "$argon2id$v=19$m=0,t=3,p=2$" + salt + "$" + key},
		{"zero passes", "$argon2id$v=19$m=65536,t=0,p=2$" + salt + "$" + key},
		{"zero threads", "$argon2id$v=19$m=65536,t=3,p=0$" + salt + "$" + key},
		{"salt not base64", "$argon2id$v=19$m=65536,t=3,p=2$!!!!$" + key},
		{"salt too short", "$argon2id$v=19$m=65536,t=3,p=2$c2hvcnQ$" + key},
		{"key not base64", "$argon2id$v=19$m=65536,t=3,p=2$" + salt + "$!!!!"},
		{"key too short", "$argon2id$v=19$m=65536,t=3,p=2$" + salt + "$c2hvcnRrZXk"},
		{"empty salt and key", "$argon2id$v=19$m=65536,t=3,p=2$$"},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if verifyPassword("anything", tc.hash) {
				t.Errorf("malformed hash %q verified", tc.hash)
			}
		})
	}
}

// The params live inside the string, so a hash written under different cost
// settings must still verify - otherwise a future cost bump locks everyone out.
func TestVerifyPasswordHonoursStoredParams(t *testing.T) {
	salt := []byte("0123456789abcdef")
	key := argon2.IDKey([]byte("hunter2"), salt, 1, 8192, 1, 32)
	hash := fmt.Sprintf("$argon2id$v=%d$m=%d,t=%d,p=%d$%s$%s",
		argon2.Version, 8192, 1, 1,
		base64.RawStdEncoding.EncodeToString(salt),
		base64.RawStdEncoding.EncodeToString(key))

	if !verifyPassword("hunter2", hash) {
		t.Error("hash with custom cost params did not verify")
	}
	if verifyPassword("hunter3", hash) {
		t.Error("wrong password verified against custom-cost hash")
	}
}

// A hash row that asks for gigabytes must be refused before argon2 allocates.
// memory > 1<<20 KiB is rejected; 1<<20 itself is allowed by the guard.
func TestVerifyPasswordParamGuard(t *testing.T) {
	salt := base64.RawStdEncoding.EncodeToString([]byte("0123456789abcdef"))
	key := base64.RawStdEncoding.EncodeToString(make([]byte, 32))

	absurd := fmt.Sprintf("$argon2id$v=19$m=%d,t=1,p=1$%s$%s", 1<<21, salt, key)
	if verifyPassword("x", absurd) {
		t.Error("2 GiB memory cost was accepted")
	}
}

package namegen

import "math/rand/v2"

var adjectives = []string{"sunny", "thorny", "round", "dark", "poisonous"}
var animals = []string{"lantana", "possum", "lizard", "fish", "bug", "kangaroo"}

func TwoWords() string {
	return adjectives[rand.IntN(len(adjectives))] + "-" + animals[rand.IntN(len(animals))]
}

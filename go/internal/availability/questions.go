package availability

import (
	_ "embed" // transliterationsJSON
	"encoding/json"
	"strings"
	"unicode"

	"golang.org/x/text/unicode/norm"
)

// required marks a required question at the end of its admin-form line.
const required = "*"

// Question is one booker question (root §I `answers[<q>]`, <q> = Key):
// Key matches [a-z0-9_]+ and is unique within its event type, Label is
// the text shown, Required whether an answer must be given.
type Question struct {
	Key      string `json:"key"`
	Label    string `json:"label"`
	Required bool   `json:"required"`
}

// transliterationsJSON is Rails' I18n default letter table (availability
// T3): a copy of fixtures/questions/transliterate.json, which is generated
// from the i18n gem. go generate refreshes the copy; the gate's
// transliterate-copy row and TestTransliterationsAreTheSharedTable refuse
// a stale one.
//
//go:generate cp ../../../fixtures/questions/transliterate.json transliterate.json
//go:embed transliterate.json
var transliterationsJSON []byte

// transliterations is the ASCII the table writes for each character it
// names.
//
//nolint:gochecknoglobals // a fixed table, read only.
var transliterations = decodeTransliterations(transliterationsJSON)

// parseQuestions reads the admin form's text (rails availability README):
// one label per line, a trailing `*` marks it required; blank lines and
// surrounding spaces are skipped.
func parseQuestions(text string) []Question {
	questions := []Question{}

	for line := range strings.Lines(text) {
		line = strings.TrimSpace(line)
		if line == "" {
			continue
		}

		label, isRequired := strings.CutSuffix(line, required)
		label = strings.TrimSpace(label)
		questions = append(questions, Question{Key: questionKey(label), Label: label, Required: isRequired})
	}

	return questions
}

// questionsText is the admin form's text for stored questions, the one
// parseQuestions reads back.
func questionsText(questions []Question) string {
	lines := make([]string, 0, len(questions))
	for _, question := range questions {
		line := question.Label
		if question.Required {
			line += " " + required
		}

		lines = append(lines, line)
	}

	return strings.Join(lines, "\n")
}

// questionKey is label lowercased, transliterated to ASCII, every run of
// other characters turned into `_` and trimmed of `_` (`What to discuss?`
// → `what_to_discuss`); "" when nothing is left.
func questionKey(label string) string {
	var key strings.Builder

	gap := false

	for _, r := range norm.NFD.String(strings.ToLower(label)) {
		if unicode.Is(unicode.Mn, r) {
			continue
		}

		for _, ascii := range transliterate(r) {
			switch {
			case ascii >= 'a' && ascii <= 'z', ascii >= '0' && ascii <= '9':
				if gap && key.Len() > 0 {
					key.WriteByte('_')
				}

				key.WriteRune(ascii)

				gap = false
			default:
				gap = true
			}
		}
	}

	return key.String()
}

// transliterate is r as the table writes it, or r itself when it names
// none; questionKey applies it after lowercasing and NFD, as Rails does.
func transliterate(r rune) string {
	if ascii, ok := transliterations[string(r)]; ok {
		return ascii
	}

	return string(r)
}

// decodeTransliterations reads the embedded table; it always decodes, as
// TestTransliterationsAreTheSharedTable holds it to the shared JSON.
func decodeTransliterations(raw []byte) map[string]string {
	table := map[string]string{}
	_ = json.Unmarshal(raw, &table)

	return table
}

// questionsValid reports whether every question has a key and no two
// share one (rails availability README).
func questionsValid(questions []Question) bool {
	seen := map[string]bool{}

	for _, question := range questions {
		if question.Key == "" || seen[question.Key] {
			return false
		}

		seen[question.Key] = true
	}

	return true
}

// decodeQuestions reads the stored jsonb list; a list that does not
// decode reads as none, since only this node writes it.
func decodeQuestions(raw []byte) []Question {
	questions := []Question{}
	_ = json.Unmarshal(raw, &questions)

	return questions
}

// encodeQuestions is the jsonb list stored for questions.
func encodeQuestions(questions []Question) []byte {
	raw, _ := json.Marshal(questions) //nolint:errchkjson // strings and bools always marshal.

	return raw
}

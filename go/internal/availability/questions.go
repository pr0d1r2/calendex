package availability

import (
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

// transliterations are the letters NFD does not take apart into an ASCII
// letter and marks, as Rails' I18n.transliterate writes them.
//
//nolint:gochecknoglobals // a fixed table, read only.
var transliterations = map[rune]string{
	'Æ': "AE", 'æ': "ae", 'Ð': "D", 'ð': "d", 'Ø': "O", 'ø': "o", 'Þ': "TH", 'þ': "th",
	'ß': "ss", 'Đ': "D", 'đ': "d", 'Ħ': "H", 'ħ': "h", 'ı': "i", 'Ł': "L", 'ł': "l",
	'Œ': "OE", 'œ': "oe", 'Ŧ': "T", 'ŧ': "t",
}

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

	for _, r := range norm.NFD.String(label) {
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

// transliterate is r as lowercase ASCII, or r itself when there is none.
func transliterate(r rune) string {
	if ascii, ok := transliterations[r]; ok {
		return strings.ToLower(ascii)
	}

	return string(unicode.ToLower(r))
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

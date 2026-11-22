package availability

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"slices"
	"testing"
)

//nolint:gochecknoglobals // test fixtures, read only.
var (
	company = Question{Key: "company", Label: "Company", Required: false}
	topic   = Question{Key: "what_to_discuss", Label: "What to discuss?", Required: true}
)

func TestParseQuestionsReadsOnePerLineAStarMarkingItRequired(t *testing.T) {
	t.Parallel()

	got := parseQuestions("Company\nWhat to discuss? *\n")
	if !slices.Equal(got, []Question{company, topic}) {
		t.Fatalf("parseQuestions() = %v; want company, topic", got)
	}
}

func TestParseQuestionsSkipsBlankLinesAndSurroundingSpaces(t *testing.T) {
	t.Parallel()

	got := parseQuestions("\n  Company  \r\n\n")
	if !slices.Equal(got, []Question{company}) {
		t.Fatalf("parseQuestions() = %v; want company", got)
	}
}

func TestParseQuestionsReadsNothingFromNothing(t *testing.T) {
	t.Parallel()

	if got := parseQuestions(""); got == nil || len(got) != 0 {
		t.Fatalf("parseQuestions(\"\") = %#v; want an empty list", got)
	}
}

func TestQuestionsTextWritesWhatParseReads(t *testing.T) {
	t.Parallel()

	if got := questionsText([]Question{company, topic}); got != "Company\nWhat to discuss? *" {
		t.Fatalf("questionsText() = %q", got)
	}
}

// rails availability README: lowercased, transliterated, runs of other
// characters one `_`, trimmed of `_`.
func TestQuestionKey(t *testing.T) {
	t.Parallel()

	for label, want := range map[string]string{
		"What to discuss?":     "what_to_discuss",
		"Company":              "company",
		"  Zażółć gęślą jaźń ": "zazolc_gesla_jazn",
		"Straße & Æsir":        "strasse_aesir",
		"Follow-up, part 2":    "follow_up_part_2",
		"__x__":                "x",
		"??":                   "",
		"✓✓":                   "",
	} {
		if got := questionKey(label); got != want {
			t.Errorf("questionKey(%q) = %q; want %q", label, got, want)
		}
	}
}

// fixture reads fixtures/questions/<name> from the repository root.
func fixture(t *testing.T, name string) []byte {
	t.Helper()

	//nolint:gosec // G304: a fixture name from this package's own tests.
	raw, err := os.ReadFile(filepath.Join("..", "..", "..", "fixtures", "questions", name))
	if err != nil {
		t.Fatal(err)
	}

	return raw
}

// The shared cases (availability T3), as Rails computes them.
func TestQuestionKeySharedCases(t *testing.T) {
	t.Parallel()

	var cases []struct {
		Label string `json:"label"`
		Key   string `json:"key"`
	}

	err := json.Unmarshal(fixture(t, "keys.json"), &cases)
	if err != nil {
		t.Fatal(err)
	}

	if len(cases) == 0 {
		t.Fatal("fixtures/questions/keys.json holds no case")
	}

	for _, c := range cases {
		if got := questionKey(c.Label); got != c.Key {
			t.Errorf("questionKey(%q) = %q; want %q", c.Label, got, c.Key)
		}
	}
}

// The embedded table is the copy `go generate` makes of the shared one.
func TestTransliterationsAreTheSharedTable(t *testing.T) {
	t.Parallel()

	if !bytes.Equal(transliterationsJSON, fixture(t, "transliterate.json")) {
		t.Error("transliterate.json is not fixtures/questions/transliterate.json; run go generate")
	}
}

func TestQuestionsValidAcceptsWellFormedAndNone(t *testing.T) {
	t.Parallel()

	if !questionsValid([]Question{company, topic}) || !questionsValid(nil) {
		t.Fatal("questionsValid() refused well-formed questions or none")
	}
}

func TestQuestionsValidRefusesALabelThatLeavesNoKey(t *testing.T) {
	t.Parallel()

	if questionsValid(parseQuestions("?? *")) {
		t.Fatal("questionsValid() accepted a label with no key")
	}
}

func TestQuestionsValidRefusesTwoQuestionsWithOneKey(t *testing.T) {
	t.Parallel()

	if questionsValid(parseQuestions("Company\ncompany *")) {
		t.Fatal("questionsValid() accepted two questions with one key")
	}
}

func TestQuestionsRoundTripThroughJSON(t *testing.T) {
	t.Parallel()

	raw := encodeQuestions([]Question{topic})
	if string(raw) != `[{"key":"what_to_discuss","label":"What to discuss?","required":true}]` {
		t.Fatalf("encodeQuestions() = %s", raw)
	}

	if got := decodeQuestions(raw); !slices.Equal(got, []Question{topic}) {
		t.Fatalf("decodeQuestions() = %v; want topic", got)
	}
}

func TestDecodeQuestionsReadsBrokenJSONAsNone(t *testing.T) {
	t.Parallel()

	if got := decodeQuestions([]byte("{")); len(got) != 0 {
		t.Fatalf("decodeQuestions(broken) = %v; want none", got)
	}
}

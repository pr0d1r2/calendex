package calendar

import "testing"

func TestWithMeetIsTheEventPlusAMeetRequestKeyedByTheBookingID(t *testing.T) {
	t.Parallel()

	if got := string(mustJSON(withMeet(invite()))); got != insertBody {
		t.Fatalf("withMeet() = %s; want %s", got, insertBody)
	}
}

func TestEventOfCarriesNoConferenceData(t *testing.T) {
	t.Parallel()

	if got := string(mustJSON(eventOf(invite()))); got != updateBody {
		t.Fatalf("eventOf() = %s; want %s", got, updateBody)
	}
}

func TestFreeBusyQueryAsksThePrimaryCalendar(t *testing.T) {
	t.Parallel()

	got := string(mustJSON(freeBusyQuery{TimeMin: "a", TimeMax: "b", Items: []calendarItem{{ID: "primary"}}}))
	if got != `{"timeMin":"a","timeMax":"b","items":[{"id":"primary"}]}` {
		t.Fatalf("freeBusyQuery = %s", got)
	}
}

package calendar

import (
	"encoding/json"
	"time"
)

// The Google Calendar JSON the API client sends and reads: the freeBusy
// query and answer, and the events resource of an invite. Field order is
// the Rails client's.

// freeBusyQuery asks the busy times of the primary calendar only.
type freeBusyQuery struct {
	TimeMin string         `json:"timeMin"`
	TimeMax string         `json:"timeMax"`
	Items   []calendarItem `json:"items"`
}

type calendarItem struct {
	ID string `json:"id"`
}

// freeBusyAnswer is the part of a freeBusy answer read: the primary
// calendar's busy list, absent meaning none.
type freeBusyAnswer struct {
	Calendars struct {
		Primary struct {
			Busy []struct {
				Start time.Time `json:"start"`
				End   time.Time `json:"end"`
			} `json:"busy"`
		} `json:"primary"`
	} `json:"calendars"`
}

// eventResource is the events-resource fields an invite sets.
type eventResource struct {
	Summary        string          `json:"summary"`
	Start          eventTime       `json:"start"`
	End            eventTime       `json:"end"`
	Attendees      []attendee      `json:"attendees"`
	ConferenceData *conferenceData `json:"conferenceData,omitempty"`
}

type eventTime struct {
	DateTime string `json:"dateTime"`
}

type attendee struct {
	Email string `json:"email"`
}

type conferenceData struct {
	CreateRequest createRequest `json:"createRequest"`
}

type createRequest struct {
	RequestID             string      `json:"requestId"`
	ConferenceSolutionKey solutionKey `json:"conferenceSolutionKey"`
}

type solutionKey struct {
	Type string `json:"type"`
}

// eventAnswer is the part of an event Google answers that is read.
type eventAnswer struct {
	ID          string `json:"id"`
	HangoutLink string `json:"hangoutLink"`
}

// mustJSON is v as JSON; the resources above are strings, slices and
// structs of them, which always marshal.
func mustJSON(v any) []byte {
	body, _ := json.Marshal(v) //nolint:errchkjson // strings and structs of them always marshal.

	return body
}

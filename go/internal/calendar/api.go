package calendar

import (
	"context"
	"fmt"
	"net/http"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"time"
)

// eventsPath is the primary calendar's events, below the API base.
const eventsPath = "/calendars/primary/events"

// api is the calendar API as the connected owner (calendar §I fn):
// free/busy and event insert | update | delete on the primary calendar at
// GOOGLE_API_BASE. A 401 gets one refresh and one retry; a second 401 is
// ErrGoogle, never another refresh (calendar:V2, .:V10).
type api struct {
	calendar *Calendar
	cred     *credential
}

// busy is the primary calendar's busy intervals in [from, to) (.:V5).
func (a *api) busy(ctx context.Context, from, to time.Time) ([]Interval, error) {
	body, err := a.call(ctx, http.MethodPost, "/freeBusy", freeBusyQuery{
		TimeMin: utc(from), TimeMax: utc(to), Items: []calendarItem{{ID: "primary"}},
	})
	if err != nil {
		return nil, err
	}

	var answer freeBusyAnswer

	err = decode(body, &answer)
	if err != nil {
		return nil, err
	}

	busy := make([]Interval, 0, len(answer.Calendars.Primary.Busy))
	for _, b := range answer.Calendars.Primary.Busy {
		busy = append(busy, Interval{Start: b.Start.UTC(), End: b.End.UTC()})
	}

	return busy, nil
}

// insertEvent inserts the invite's event with a Meet link (.:V6).
func (a *api) insertEvent(ctx context.Context, invite Invite) (*Event, error) {
	return a.event(ctx, http.MethodPost, eventsPath+"?conferenceDataVersion=1", withMeet(invite))
}

// updateEvent moves or renames the event to match the invite (.:V7).
func (a *api) updateEvent(ctx context.Context, id string, invite Invite) (*Event, error) {
	return a.event(ctx, http.MethodPatch, eventPath(id), eventOf(invite))
}

// deleteEvent deletes the event (.:V7); one Google no longer has (404 or
// 410) is deleted already, so a retried cancel is done (.:V6).
func (a *api) deleteEvent(ctx context.Context, id string) error {
	_, err := a.call(ctx, http.MethodDelete, eventPath(id), nil, http.StatusNotFound, http.StatusGone)

	return err
}

// event sends an events resource and reads back the event Google holds.
func (a *api) event(ctx context.Context, method, path string, resource eventResource) (*Event, error) {
	body, err := a.call(ctx, method, path, resource)
	if err != nil {
		return nil, err
	}

	var answer eventAnswer

	err = decode(body, &answer)
	if err != nil {
		return nil, err
	}

	if answer.ID == "" {
		return nil, fmt.Errorf("%w: Google answered an event without an id", ErrGoogle)
	}

	return &Event{ID: answer.ID, MeetURL: answer.HangoutLink}, nil
}

// call is the 2xx body of a call, refreshing once on 401; payload nil
// sends no body. A status in done counts as success, with no body.
func (a *api) call(ctx context.Context, method, path string, payload any, done ...int) ([]byte, error) {
	target := a.calendar.cfg.APIBase + "/calendar/v3" + path

	var body []byte
	if payload != nil {
		body = mustJSON(payload)
	}

	rep, err := a.attempt(ctx, method, target, body)
	if err == nil && rep.status == http.StatusUnauthorized {
		rep, err = a.refreshed(ctx, method, target, body)
	}

	if err != nil {
		return nil, err
	}

	if slices.Contains(done, rep.status) {
		return nil, nil
	}

	return rep.ok()
}

// refreshed is the request again after one refresh of the access token.
func (a *api) refreshed(ctx context.Context, method, target string, body []byte) (reply, error) {
	tok, err := a.calendar.refresh(ctx, a.cred.refreshToken)
	if err != nil {
		return reply{}, err
	}

	err = a.calendar.renew(ctx, a.cred, tok)
	if err != nil {
		return reply{}, err
	}

	return a.attempt(ctx, method, target, body)
}

// attempt sends the request with the current access token.
func (a *api) attempt(ctx context.Context, method, target string, body []byte) (reply, error) {
	req, err := jsonRequest(ctx, method, target, body, a.cred.accessToken)
	if err != nil {
		return reply{}, err
	}

	return a.calendar.perform(req)
}

// eventPath is an event's path below the API base, its id escaped as
// Rails' ERB::Util.url_encode does: all but A-Z a-z 0-9 - _ . ~.
func eventPath(id string) string {
	return eventsPath + "/" + strings.ReplaceAll(url.QueryEscape(id), "+", "%20")
}

// withMeet is the insert body: the event plus a Meet request keyed by the
// booking id, so a retried insert asks for the same conference (.:V6).
func withMeet(invite Invite) eventResource {
	resource := eventOf(invite)
	resource.ConferenceData = &conferenceData{CreateRequest: createRequest{
		RequestID:             strconv.FormatInt(invite.ID, 10),
		ConferenceSolutionKey: solutionKey{Type: "hangoutsMeet"},
	}}

	return resource
}

// eventOf is the events-resource fields an invite sets (update sends
// these, without conferenceData).
func eventOf(invite Invite) eventResource {
	return eventResource{
		Summary:   invite.Summary,
		Start:     eventTime{DateTime: utc(invite.StartAt)},
		End:       eventTime{DateTime: utc(invite.EndAt)},
		Attendees: []attendee{{Email: invite.Email}},
	}
}

// utc is t as Google reads it: ISO 8601 in UTC, whole seconds.
func utc(t time.Time) string { return t.UTC().Format(time.RFC3339) }

package slots

import (
	"errors"
	"slices"
	"testing"
)

func TestSpanOfReadsHHMM(t *testing.T) {
	t.Parallel()

	got, err := spanOf("09:05", "23:59")
	if err != nil || got != (span{from: 545, to: 1439}) {
		t.Errorf("got %v, %v", got, err)
	}
}

func TestSpanOfRefusesWhatIsNotAClock(t *testing.T) {
	t.Parallel()

	for _, times := range [][2]string{{"0900", at1000}, {at0900, "x:00"}, {at0900, "10:xx"}} {
		_, err := spanOf(times[0], times[1])
		if !errors.Is(err, ErrClock) {
			t.Errorf("%v: got %v, want ErrClock", times, err)
		}
	}
}

func TestSpanReaches(t *testing.T) {
	t.Parallel()

	s := span{from: 540, to: 600}

	touching, overlapping, apart := span{from: 600, to: 660}, span{from: 570, to: 660}, span{from: 601, to: 660}
	if !s.reaches(touching) || !s.reaches(overlapping) || s.reaches(apart) {
		t.Error("a span reaches the ones it touches or overlaps, only")
	}
}

func TestSpanJoin(t *testing.T) {
	t.Parallel()

	s := span{from: 540, to: 600}
	if got := s.join(span{from: 570, to: 660}); got != (span{from: 540, to: 660}) {
		t.Errorf("got %v", got)
	}

	if got := s.join(span{from: 550, to: 560}); got != s {
		t.Errorf("got %v", got)
	}
}

func TestSpanOverlaps(t *testing.T) {
	t.Parallel()

	s := span{from: 540, to: 600}
	if !s.overlaps(570, 630) || s.overlaps(600, 630) || s.overlaps(510, 540) {
		t.Error("touching ends do not overlap")
	}
}

func TestSpanGrid(t *testing.T) {
	t.Parallel()

	s := span{from: 540, to: 640}
	if got := s.grid(30); !slices.Equal(got, []int{540, 570, 600}) {
		t.Errorf("got %v", got)
	}

	if got := s.grid(0); got != nil {
		t.Errorf("a length below one minute has no grid, got %v", got)
	}
}

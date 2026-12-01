package main

import (
	"encoding/json"
	"math"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func validSession() workoutSession {
	return workoutSession{
		ID:           "7ad3f670-93d4-4ec9-b2ca-94bead16f483",
		CycleEntryID: "ee84d399-941a-4cc5-a599-69c3b3bc3c14",
		PlanID:       "a2bd768b-9b56-44e4-9442-b896f796a5b6",
		Status:       "in_progress",
		StartedAt:    time.Date(2026, 10, 4, 9, 0, 0, 0, time.UTC),
		Movements: []executedMovement{{
			ID:             "e91a065c-45ba-4caf-8551-8ce28b16b692",
			PlanExerciseID: "dc9f0b52-1577-43c1-92c1-10f937792cc3",
			Name:           "Bench press",
			PlannedSets:    1,
			TargetReps:     8,
			Status:         "pending",
		}},
	}
}

func TestSetMeasurementsRoundTripAndValidation(t *testing.T) {
	s := validSession()
	weight, reps, rir := 50.5, 8, 2
	s.Movements[0].Sets = []workoutSet{{
		ID: "f2c31c7f-45ea-4550-bd48-209f97ea3176", SetNumber: 1,
		StartedAt: s.StartedAt, WeightKg: &weight, ActualReps: &reps, RIR: &rir,
	}}
	if err := validateWorkoutSession(s); err != nil {
		t.Fatal(err)
	}
	data, err := json.Marshal(s)
	if err != nil {
		t.Fatal(err)
	}
	var decoded workoutSession
	if err := json.Unmarshal(data, &decoded); err != nil {
		t.Fatal(err)
	}
	got := decoded.Movements[0].Sets[0]
	if *got.WeightKg != weight || *got.ActualReps != reps || *got.RIR != rir {
		t.Fatal("set measurements were not preserved")
	}
	for _, invalid := range []float64{-1, 2001, math.NaN(), math.Inf(1)} {
		weight = invalid
		if validateWorkoutSession(s) == nil {
			t.Errorf("accepted invalid weight %v", invalid)
		}
	}
	weight = 0
	reps = 0
	rir = 10
	if err := validateWorkoutSession(s); err != nil {
		t.Fatalf("valid zero-load set rejected: %v", err)
	}
	reps = -1
	if validateWorkoutSession(s) == nil {
		t.Fatal("accepted negative reps")
	}
	reps = 8
	rir = 11
	if validateWorkoutSession(s) == nil {
		t.Fatal("accepted RIR above 10")
	}
}

func TestTrainingSettingsRoundTripAndValidation(t *testing.T) {
	s := validSession()
	targetWeight, workingWeight, targetRest, rest := 50.0, 45.0, 90, 60
	movement := &s.Movements[0]
	movement.TargetWeightKg, movement.WorkingWeightKg = &targetWeight, &workingWeight
	movement.TargetRestSeconds, movement.RestSeconds = &targetRest, &rest
	movement.BodyParts = []string{"chest"}
	if err := validateWorkoutSession(s); err != nil {
		t.Fatal(err)
	}
	data, err := json.Marshal(s)
	if err != nil {
		t.Fatal(err)
	}
	var decoded workoutSession
	if err := json.Unmarshal(data, &decoded); err != nil {
		t.Fatal(err)
	}
	got := decoded.Movements[0]
	if *got.TargetWeightKg != 50 || *got.WorkingWeightKg != 45 || *got.TargetRestSeconds != 90 || *got.RestSeconds != 60 || got.BodyParts[0] != "chest" {
		t.Fatal("planned and working settings were not preserved independently")
	}
	for _, invalid := range []float64{-1, 2001, math.NaN(), math.Inf(1)} {
		targetWeight = invalid
		if validateWorkoutSession(s) == nil {
			t.Errorf("accepted invalid target weight %v", invalid)
		}
	}
	targetWeight = 50
	rest = 3601
	if validateWorkoutSession(s) == nil {
		t.Fatal("accepted invalid rest target")
	}
	rest = 0
	workingWeight = 0
	if err := validateWorkoutSession(s); err != nil {
		t.Fatal(err)
	}
}

func TestValidateWorkoutSession(t *testing.T) {
	tests := []struct {
		name   string
		modify func(*workoutSession)
	}{
		{"invalid UUID", func(s *workoutSession) { s.ID = "invalid" }},
		{"missing start time", func(s *workoutSession) { s.StartedAt = time.Time{} }},
		{"missing movements", func(s *workoutSession) { s.Movements = nil }},
		{"invalid status", func(s *workoutSession) { s.Status = "unknown" }},
		{"completed without end time", func(s *workoutSession) { s.Status = "completed" }},
		{"duplicate movements", func(s *workoutSession) {
			s.Movements = append(s.Movements, s.Movements[0])
		}},
		{"multiple busy movements", func(s *workoutSession) {
			s.Movements[0].Status = "active"
			other := s.Movements[0]
			other.ID = "b47b696f-6390-4fd1-a801-450079f057dc"
			other.PlanExerciseID = "f2c31c7f-45ea-4550-bd48-209f97ea3176"
			other.Status = "resting"
			s.Movements = append(s.Movements, other)
		}},
		{"set ends before it starts", func(s *workoutSession) {
			end := s.StartedAt.Add(-time.Second)
			s.Movements[0].Sets = []workoutSet{{
				ID: "f2c31c7f-45ea-4550-bd48-209f97ea3176", SetNumber: 1,
				StartedAt: s.StartedAt, EndedAt: &end,
			}}
		}},
	}
	if err := validateWorkoutSession(validSession()); err != nil {
		t.Fatalf("valid session rejected: %v", err)
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			s := validSession()
			tt.modify(&s)
			if err := validateWorkoutSession(s); err == nil {
				t.Fatal("invalid session accepted")
			}
		})
	}
}

func TestSaveWorkoutSessionRejectsInvalidJSON(t *testing.T) {
	a := &api{}
	for _, body := range []string{"{", `{"unknown":true}`, `{}`} {
		request := httptest.NewRequest(http.MethodPost, "/api/v1/workout-sessions", strings.NewReader(body))
		response := httptest.NewRecorder()
		a.saveWorkoutSession(response, request)
		if response.Code != http.StatusBadRequest {
			t.Errorf("body %q: got status %d, want 400", body, response.Code)
		}
	}
}

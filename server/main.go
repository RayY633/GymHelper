package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"log"
	"math"
	"net/http"
	"os"
	"regexp"
	"strconv"
	"strings"
	"time"

	_ "github.com/jackc/pgx/v5/stdlib"
)

type workout struct {
	ID        string     `json:"id"`
	StartedAt time.Time  `json:"started_at"`
	EndedAt   *time.Time `json:"ended_at"`
	Notes     string     `json:"notes"`
	CreatedAt time.Time  `json:"created_at,omitempty"`
	UpdatedAt time.Time  `json:"updated_at,omitempty"`
}

type planExercise struct {
	ID          string   `json:"id"`
	Name        string   `json:"name"`
	BodyParts   []string `json:"body_parts"`
	Sets        int      `json:"sets"`
	Reps        int      `json:"reps"`
	Position    int      `json:"position"`
	WeightKg    *float64 `json:"weight_kg,omitempty"`
	RestSeconds *int     `json:"rest_seconds,omitempty"`
}

type trainingPlan struct {
	ID        string         `json:"id"`
	Name      string         `json:"name"`
	Exercises []planExercise `json:"exercises"`
	CreatedAt time.Time      `json:"created_at,omitempty"`
	UpdatedAt time.Time      `json:"updated_at,omitempty"`
}

type cycleEntry struct {
	ID              string  `json:"id"`
	CycleID         string  `json:"cycle_id,omitempty"`
	PlanID          string  `json:"plan_id"`
	ScheduledDate   string  `json:"scheduled_date"`
	Completed       bool    `json:"completed"`
	ReminderTime    *string `json:"reminder_time"`
	ReminderMessage string  `json:"reminder_message"`
	Position        int     `json:"position"`
	PlanName        string  `json:"plan_name,omitempty"`
	CycleName       string  `json:"cycle_name,omitempty"`
}

type trainingCycle struct {
	ID        string       `json:"id"`
	Name      string       `json:"name"`
	StartsOn  string       `json:"starts_on"`
	EndsOn    string       `json:"ends_on"`
	Entries   []cycleEntry `json:"entries"`
	CreatedAt time.Time    `json:"created_at,omitempty"`
	UpdatedAt time.Time    `json:"updated_at,omitempty"`
}

type workoutSession struct {
	ID           string             `json:"id"`
	CycleEntryID string             `json:"cycle_entry_id"`
	PlanID       string             `json:"plan_id"`
	Status       string             `json:"status"`
	StartedAt    time.Time          `json:"started_at"`
	EndedAt      *time.Time         `json:"ended_at"`
	Movements    []executedMovement `json:"movements"`
}

type executedMovement struct {
	ID                string       `json:"id"`
	PlanExerciseID    string       `json:"plan_exercise_id"`
	Name              string       `json:"name"`
	PlannedSets       int          `json:"planned_sets"`
	TargetReps        int          `json:"target_reps"`
	Position          int          `json:"position"`
	Status            string       `json:"status"`
	CompletedAt       *time.Time   `json:"completed_at"`
	Sets              []workoutSet `json:"sets"`
	BodyParts         []string     `json:"body_parts,omitempty"`
	TargetWeightKg    *float64     `json:"target_weight_kg,omitempty"`
	TargetRestSeconds *int         `json:"target_rest_seconds,omitempty"`
	WorkingWeightKg   *float64     `json:"working_weight_kg,omitempty"`
	RestSeconds       *int         `json:"rest_seconds,omitempty"`
}

type workoutSet struct {
	ID            string     `json:"id"`
	SetNumber     int        `json:"set_number"`
	StartedAt     time.Time  `json:"started_at"`
	EndedAt       *time.Time `json:"ended_at"`
	RestStartedAt *time.Time `json:"rest_started_at"`
	RestEndedAt   *time.Time `json:"rest_ended_at"`
	WeightKg      *float64   `json:"weight_kg,omitempty"`
	ActualReps    *int       `json:"actual_reps,omitempty"`
	RIR           *int       `json:"rir,omitempty"`
	IsWarmup      bool       `json:"is_warmup,omitempty"`
}

type api struct {
	db *sql.DB
}

var uuidPattern = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$`)

func main() {
	databaseURL := os.Getenv("DATABASE_URL")
	if databaseURL == "" {
		log.Fatal("DATABASE_URL is required")
	}

	db, err := sql.Open("pgx", databaseURL)
	if err != nil {
		log.Fatal(err)
	}
	defer db.Close()

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if err := db.PingContext(ctx); err != nil {
		log.Fatalf("connect to database: %v", err)
	}
	if err := ensureSchema(ctx, db); err != nil {
		log.Fatalf("initialize database schema: %v", err)
	}

	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}

	handler := &api{db: db}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", handler.health)
	mux.HandleFunc("GET /api/v1/workouts", handler.listWorkouts)
	mux.HandleFunc("POST /api/v1/workouts", handler.createWorkout)
	mux.HandleFunc("GET /api/v1/plans", handler.listPlans)
	mux.HandleFunc("POST /api/v1/plans", handler.savePlan)
	mux.HandleFunc("GET /api/v1/cycles", handler.listCycles)
	mux.HandleFunc("POST /api/v1/cycles", handler.saveCycle)
	mux.HandleFunc("GET /api/v1/calendar", handler.listCalendarDate)
	mux.HandleFunc("POST /api/v1/workout-sessions", handler.saveWorkoutSession)
	mux.HandleFunc("GET /api/v1/workout-sessions", handler.getWorkoutSession)

	server := &http.Server{
		Addr:              ":" + port,
		Handler:           mux,
		ReadHeaderTimeout: 5 * time.Second,
	}
	log.Printf("GymHelper API listening on :%s", port)
	log.Fatal(server.ListenAndServe())
}

func ensureSchema(ctx context.Context, db *sql.DB) error {
	_, err := db.ExecContext(ctx, `
		CREATE TABLE IF NOT EXISTS workouts (
			id UUID PRIMARY KEY,
			started_at TIMESTAMPTZ NOT NULL,
			ended_at TIMESTAMPTZ,
			notes TEXT NOT NULL DEFAULT '',
			created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
			updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
			CHECK (ended_at IS NULL OR ended_at >= started_at)
		)`)
	if err != nil {
		return err
	}
	_, err = db.ExecContext(ctx, `
		CREATE TABLE IF NOT EXISTS training_plans (
			id UUID PRIMARY KEY,
			name TEXT NOT NULL,
			created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
			updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
		)`)
	if err != nil {
		return err
	}
	_, err = db.ExecContext(ctx, `
		CREATE TABLE IF NOT EXISTS plan_exercises (
			id UUID PRIMARY KEY,
			plan_id UUID NOT NULL REFERENCES training_plans(id) ON DELETE CASCADE,
			name TEXT NOT NULL,
			body_parts JSONB NOT NULL,
			sets INTEGER NOT NULL CHECK (sets BETWEEN 1 AND 100),
			reps INTEGER NOT NULL CHECK (reps BETWEEN 1 AND 1000),
			position INTEGER NOT NULL,
			UNIQUE (plan_id, position)
		)`)
	if err != nil {
		return err
	}
	_, err = db.ExecContext(ctx, `
		ALTER TABLE plan_exercises
		ADD COLUMN IF NOT EXISTS weight_kg DOUBLE PRECISION CHECK (weight_kg BETWEEN 0 AND 2000),
		ADD COLUMN IF NOT EXISTS rest_seconds INTEGER CHECK (rest_seconds BETWEEN 0 AND 3600)`)
	if err != nil {
		return err
	}
	_, err = db.ExecContext(ctx, `
		CREATE TABLE IF NOT EXISTS training_cycles (
			id UUID PRIMARY KEY,
			name TEXT NOT NULL,
			starts_on DATE NOT NULL,
			ends_on DATE NOT NULL,
			created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
			updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
			CHECK (ends_on >= starts_on)
		)`)
	if err != nil {
		return err
	}
	_, err = db.ExecContext(ctx, `
		CREATE TABLE IF NOT EXISTS cycle_entries (
			id UUID PRIMARY KEY,
			cycle_id UUID NOT NULL REFERENCES training_cycles(id) ON DELETE CASCADE,
			plan_id UUID NOT NULL REFERENCES training_plans(id),
			scheduled_date DATE NOT NULL,
			completed BOOLEAN NOT NULL DEFAULT FALSE,
			reminder_time TEXT,
			reminder_message TEXT NOT NULL DEFAULT '',
			position INTEGER NOT NULL,
			UNIQUE (cycle_id, position)
		)`)
	if err != nil {
		return err
	}
	_, err = db.ExecContext(ctx, `
		CREATE INDEX IF NOT EXISTS cycle_entries_date_idx
		ON cycle_entries(scheduled_date)`)
	if err != nil {
		return err
	}
	_, err = db.ExecContext(ctx, `
		CREATE TABLE IF NOT EXISTS workout_sessions (
			id UUID PRIMARY KEY,
			cycle_entry_id UUID NOT NULL UNIQUE REFERENCES cycle_entries(id),
			plan_id UUID NOT NULL REFERENCES training_plans(id),
			status TEXT NOT NULL CHECK (status IN ('in_progress', 'completed')),
			started_at TIMESTAMPTZ NOT NULL,
			ended_at TIMESTAMPTZ,
			snapshot JSONB NOT NULL,
			updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
			CHECK (ended_at IS NULL OR ended_at >= started_at)
		)`)
	return err
}

func (a *api) saveWorkoutSession(w http.ResponseWriter, r *http.Request) {
	r.Body = http.MaxBytesReader(w, r.Body, 2<<20)
	var item workoutSession
	decoder := json.NewDecoder(r.Body)
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&item); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	if err := validateWorkoutSession(item); err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}

	var planID string
	err := a.db.QueryRowContext(r.Context(), `
		SELECT plan_id FROM cycle_entries WHERE id = $1`, item.CycleEntryID).Scan(&planID)
	if errors.Is(err, sql.ErrNoRows) {
		writeError(w, http.StatusNotFound, "calendar entry not found")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not verify calendar entry")
		return
	}
	if planID != item.PlanID {
		writeError(w, http.StatusBadRequest, "session plan does not match the calendar entry")
		return
	}

	snapshot, err := json.Marshal(item)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not encode workout session")
		return
	}
	tx, err := a.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not save workout session")
		return
	}
	defer tx.Rollback()
	_, err = tx.ExecContext(r.Context(), `
		INSERT INTO workout_sessions
			(id, cycle_entry_id, plan_id, status, started_at, ended_at, snapshot)
		VALUES ($1, $2, $3, $4, $5, $6, $7::jsonb)
		ON CONFLICT (id) DO UPDATE SET
			status = EXCLUDED.status,
			started_at = EXCLUDED.started_at,
			ended_at = EXCLUDED.ended_at,
			snapshot = EXCLUDED.snapshot,
			updated_at = NOW()`,
		item.ID, item.CycleEntryID, item.PlanID, item.Status, item.StartedAt, item.EndedAt, string(snapshot),
	)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not save workout session")
		return
	}
	if item.Status == "completed" {
		if _, err := tx.ExecContext(r.Context(), `
			UPDATE cycle_entries SET completed = TRUE WHERE id = $1`, item.CycleEntryID); err != nil {
			writeError(w, http.StatusInternalServerError, "could not complete calendar entry")
			return
		}
	}
	if err := tx.Commit(); err != nil {
		writeError(w, http.StatusInternalServerError, "could not save workout session")
		return
	}
	writeJSON(w, http.StatusOK, item)
}

func (a *api) getWorkoutSession(w http.ResponseWriter, r *http.Request) {
	cycleEntryID := r.URL.Query().Get("cycle_entry_id")
	if !uuidPattern.MatchString(cycleEntryID) {
		writeError(w, http.StatusBadRequest, "cycle_entry_id must be a UUID")
		return
	}
	var snapshot []byte
	err := a.db.QueryRowContext(r.Context(), `
		SELECT snapshot FROM workout_sessions WHERE cycle_entry_id = $1`, cycleEntryID).Scan(&snapshot)
	if errors.Is(err, sql.ErrNoRows) {
		writeError(w, http.StatusNotFound, "workout session not found")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not read workout session")
		return
	}
	var item workoutSession
	if err := json.Unmarshal(snapshot, &item); err != nil {
		writeError(w, http.StatusInternalServerError, "could not decode workout session")
		return
	}
	writeJSON(w, http.StatusOK, item)
}

func validateWorkoutSession(item workoutSession) error {
	if !uuidPattern.MatchString(item.ID) || !uuidPattern.MatchString(item.CycleEntryID) || !uuidPattern.MatchString(item.PlanID) || item.StartedAt.IsZero() {
		return errors.New("session requires valid IDs and a start time")
	}
	if item.Status != "in_progress" && item.Status != "completed" {
		return errors.New("session status is invalid")
	}
	if item.EndedAt != nil && item.EndedAt.Before(item.StartedAt) {
		return errors.New("session end time must not be before its start time")
	}
	if item.Status == "completed" && item.EndedAt == nil {
		return errors.New("completed session requires an end time")
	}
	if len(item.Movements) == 0 {
		return errors.New("session must contain movements")
	}
	seenMovementIDs := make(map[string]struct{}, len(item.Movements))
	seenExerciseIDs := make(map[string]struct{}, len(item.Movements))
	activeMovements := 0
	for _, movement := range item.Movements {
		if !validTrainingSettings(movement.TargetWeightKg, movement.TargetRestSeconds) || !validTrainingSettings(movement.WorkingWeightKg, movement.RestSeconds) || len(movement.BodyParts) > 8 {
			return errors.New("movement weight or rest targets are invalid")
		}
		for _, part := range movement.BodyParts {
			if strings.TrimSpace(part) == "" || len(part) > 40 {
				return errors.New("movement body part is invalid")
			}
		}
		if !uuidPattern.MatchString(movement.ID) || !uuidPattern.MatchString(movement.PlanExerciseID) || movement.Name == "" || movement.PlannedSets < 1 || movement.TargetReps < 1 || movement.Position < 0 {
			return errors.New("movement details are invalid")
		}
		if _, exists := seenMovementIDs[movement.ID]; exists {
			return errors.New("movement IDs must be unique")
		}
		if _, exists := seenExerciseIDs[movement.PlanExerciseID]; exists {
			return errors.New("plan exercises must be unique within a session")
		}
		seenMovementIDs[movement.ID] = struct{}{}
		seenExerciseIDs[movement.PlanExerciseID] = struct{}{}
		if movement.Status != "pending" && movement.Status != "active" && movement.Status != "resting" && movement.Status != "completed" {
			return errors.New("movement status is invalid")
		}
		if movement.Status == "active" || movement.Status == "resting" {
			activeMovements++
		}
		if len(movement.Sets) > movement.PlannedSets {
			return errors.New("movement has more recorded sets than planned")
		}
		for index, set := range movement.Sets {
			if set.WeightKg != nil && (math.IsNaN(*set.WeightKg) || math.IsInf(*set.WeightKg, 0) || *set.WeightKg < 0 || *set.WeightKg > 2000) ||
				set.ActualReps != nil && (*set.ActualReps < 0 || *set.ActualReps > 1000) ||
				set.RIR != nil && (*set.RIR < 0 || *set.RIR > 10) {
				return errors.New("set weight, actual reps, or RIR is invalid")
			}
			if !uuidPattern.MatchString(set.ID) || set.SetNumber != index+1 || set.StartedAt.IsZero() {
				return errors.New("set details are invalid")
			}
			if set.EndedAt != nil && set.EndedAt.Before(set.StartedAt) {
				return errors.New("set end time must not be before its start time")
			}
			if set.RestStartedAt != nil && (set.EndedAt == nil || set.RestStartedAt.Before(*set.EndedAt)) {
				return errors.New("rest must start after a set ends")
			}
			if set.RestEndedAt != nil && (set.RestStartedAt == nil || set.RestEndedAt.Before(*set.RestStartedAt)) {
				return errors.New("rest end time is invalid")
			}
		}
		if movement.Status == "completed" && (len(movement.Sets) != movement.PlannedSets || movement.CompletedAt == nil) {
			return errors.New("completed movement must have all planned sets")
		}
	}
	if activeMovements > 1 {
		return errors.New("only one movement may be active or resting")
	}
	if item.Status == "completed" {
		for _, movement := range item.Movements {
			if movement.Status != "completed" {
				return errors.New("all movements must be complete before the session ends")
			}
		}
	}
	return nil
}

func validTrainingSettings(weight *float64, rest *int) bool {
	return (weight == nil || !math.IsNaN(*weight) && !math.IsInf(*weight, 0) && *weight >= 0 && *weight <= 2000) &&
		(rest == nil || *rest >= 0 && *rest <= 3600)
}

func (a *api) saveCycle(w http.ResponseWriter, r *http.Request) {
	r.Body = http.MaxBytesReader(w, r.Body, 1<<20)
	var item trainingCycle
	decoder := json.NewDecoder(r.Body)
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&item); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	item.Name = strings.TrimSpace(item.Name)
	startDate, startErr := time.Parse("2006-01-02", item.StartsOn)
	endDate, endErr := time.Parse("2006-01-02", item.EndsOn)
	if !uuidPattern.MatchString(item.ID) || item.Name == "" || len(item.Name) > 100 || startErr != nil || endErr != nil || endDate.Before(startDate) || len(item.Entries) > 500 {
		writeError(w, http.StatusBadRequest, "cycle requires a UUID, name, valid date range, and at most 500 entries")
		return
	}
	seenIDs := make(map[string]struct{}, len(item.Entries))
	for index := range item.Entries {
		entry := &item.Entries[index]
		entryDate, err := time.Parse("2006-01-02", entry.ScheduledDate)
		if !uuidPattern.MatchString(entry.ID) || !uuidPattern.MatchString(entry.PlanID) || err != nil || entryDate.Before(startDate) || entryDate.After(endDate) {
			writeError(w, http.StatusBadRequest, "each calendar entry requires valid IDs and a date inside the cycle")
			return
		}
		if _, exists := seenIDs[entry.ID]; exists {
			writeError(w, http.StatusBadRequest, "calendar entry IDs must be unique within a cycle")
			return
		}
		seenIDs[entry.ID] = struct{}{}
		entry.CycleID = item.ID
		entry.Position = index
		entry.ReminderMessage = strings.TrimSpace(entry.ReminderMessage)
		if entry.ReminderTime == nil {
			entry.ReminderMessage = ""
		} else if _, err := time.Parse("15:04", *entry.ReminderTime); err != nil || entry.ReminderMessage == "" || len(entry.ReminderMessage) > 200 {
			writeError(w, http.StatusBadRequest, "reminders require a valid local time and a message up to 200 characters")
			return
		}
	}

	tx, err := a.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not save cycle")
		return
	}
	defer tx.Rollback()
	existingRows, err := tx.QueryContext(r.Context(), `
		SELECT e.id::text, e.plan_id::text, e.scheduled_date::text,
			EXISTS (SELECT 1 FROM workout_sessions s WHERE s.cycle_entry_id = e.id)
		FROM cycle_entries e WHERE e.cycle_id = $1`, item.ID)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not inspect calendar entries")
		return
	}
	type storedEntry struct {
		planID      string
		scheduledOn string
		hasSession  bool
	}
	existingEntries := make(map[string]storedEntry)
	for existingRows.Next() {
		var id string
		var stored storedEntry
		if err := existingRows.Scan(&id, &stored.planID, &stored.scheduledOn, &stored.hasSession); err != nil {
			existingRows.Close()
			writeError(w, http.StatusInternalServerError, "could not inspect calendar entries")
			return
		}
		existingEntries[id] = stored
	}
	if err := existingRows.Err(); err != nil {
		existingRows.Close()
		writeError(w, http.StatusInternalServerError, "could not inspect calendar entries")
		return
	}
	if err := existingRows.Close(); err != nil {
		writeError(w, http.StatusInternalServerError, "could not inspect calendar entries")
		return
	}
	incomingEntries := make(map[string]cycleEntry, len(item.Entries))
	for _, entry := range item.Entries {
		incomingEntries[entry.ID] = entry
	}
	for id, stored := range existingEntries {
		incoming, exists := incomingEntries[id]
		if stored.hasSession && (!exists || incoming.PlanID != stored.planID || incoming.ScheduledDate != stored.scheduledOn) {
			writeError(w, http.StatusConflict, "calendar entries with workout history cannot be removed or reassigned")
			return
		}
	}
	err = tx.QueryRowContext(r.Context(), `
		INSERT INTO training_cycles (id, name, starts_on, ends_on)
		VALUES ($1, $2, $3::date, $4::date)
		ON CONFLICT (id) DO UPDATE SET
			name = EXCLUDED.name,
			starts_on = EXCLUDED.starts_on,
			ends_on = EXCLUDED.ends_on,
			updated_at = NOW()
		RETURNING created_at, updated_at`, item.ID, item.Name, item.StartsOn, item.EndsOn,
	).Scan(&item.CreatedAt, &item.UpdatedAt)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not save cycle")
		return
	}
	if _, err := tx.ExecContext(r.Context(), `
		UPDATE cycle_entries SET position = position + 10000 WHERE cycle_id = $1`, item.ID); err != nil {
		writeError(w, http.StatusInternalServerError, "could not reorder calendar entries")
		return
	}
	for _, entry := range item.Entries {
		result, err := tx.ExecContext(r.Context(), `
			INSERT INTO cycle_entries
				(id, cycle_id, plan_id, scheduled_date, completed, reminder_time, reminder_message, position)
			VALUES ($1, $2, $3, $4::date, $5, $6, $7, $8)
			ON CONFLICT (id) DO UPDATE SET
				cycle_id = EXCLUDED.cycle_id,
				plan_id = EXCLUDED.plan_id,
				scheduled_date = EXCLUDED.scheduled_date,
				completed = cycle_entries.completed OR EXCLUDED.completed,
				reminder_time = EXCLUDED.reminder_time,
				reminder_message = EXCLUDED.reminder_message,
				position = EXCLUDED.position
			WHERE cycle_entries.cycle_id = EXCLUDED.cycle_id`,
			entry.ID, item.ID, entry.PlanID, entry.ScheduledDate, entry.Completed, entry.ReminderTime, entry.ReminderMessage, entry.Position,
		)
		if err != nil {
			writeError(w, http.StatusInternalServerError, "could not save calendar entry")
			return
		}
		if affected, err := result.RowsAffected(); err != nil || affected == 0 {
			writeError(w, http.StatusConflict, "calendar entry ID is already used by another cycle")
			return
		}
	}
	for id := range existingEntries {
		if _, exists := incomingEntries[id]; !exists {
			if _, err := tx.ExecContext(r.Context(), `
				DELETE FROM cycle_entries WHERE id = $1 AND cycle_id = $2`, id, item.ID); err != nil {
				writeError(w, http.StatusInternalServerError, "could not remove calendar entry")
				return
			}
		}
	}
	if err := tx.Commit(); err != nil {
		writeError(w, http.StatusInternalServerError, "could not save cycle")
		return
	}
	writeJSON(w, http.StatusOK, item)
}

func (a *api) listCycles(w http.ResponseWriter, r *http.Request) {
	rows, err := a.db.QueryContext(r.Context(), `
		SELECT id, name, starts_on::text, ends_on::text, created_at, updated_at
		FROM training_cycles ORDER BY starts_on DESC`)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not list cycles")
		return
	}
	items := make([]trainingCycle, 0)
	for rows.Next() {
		var item trainingCycle
		if err := rows.Scan(&item.ID, &item.Name, &item.StartsOn, &item.EndsOn, &item.CreatedAt, &item.UpdatedAt); err != nil {
			rows.Close()
			writeError(w, http.StatusInternalServerError, "could not read cycles")
			return
		}
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		writeError(w, http.StatusInternalServerError, "could not read cycles")
		return
	}
	if err := rows.Close(); err != nil {
		writeError(w, http.StatusInternalServerError, "could not read cycles")
		return
	}
	for index := range items {
		entries, err := a.cycleEntries(r.Context(), items[index].ID)
		if err != nil {
			writeError(w, http.StatusInternalServerError, "could not read calendar entries")
			return
		}
		items[index].Entries = entries
	}
	writeJSON(w, http.StatusOK, items)
}

func (a *api) listCalendarDate(w http.ResponseWriter, r *http.Request) {
	date := r.URL.Query().Get("date")
	if _, err := time.Parse("2006-01-02", date); err != nil {
		writeError(w, http.StatusBadRequest, "date must use YYYY-MM-DD")
		return
	}
	rows, err := a.db.QueryContext(r.Context(), `
		SELECT e.id, e.cycle_id, e.plan_id, e.scheduled_date::text, e.completed,
			e.reminder_time, e.reminder_message, e.position, p.name, c.name
		FROM cycle_entries e
		JOIN training_plans p ON p.id = e.plan_id
		JOIN training_cycles c ON c.id = e.cycle_id
		WHERE e.scheduled_date = $1::date
		ORDER BY c.name, e.position`, date)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not read calendar")
		return
	}
	items, err := scanCycleEntries(rows)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not read calendar")
		return
	}
	writeJSON(w, http.StatusOK, items)
}

func (a *api) cycleEntries(ctx context.Context, cycleID string) ([]cycleEntry, error) {
	rows, err := a.db.QueryContext(ctx, `
		SELECT e.id, e.cycle_id, e.plan_id, e.scheduled_date::text, e.completed,
			e.reminder_time, e.reminder_message, e.position, p.name, c.name
		FROM cycle_entries e
		JOIN training_plans p ON p.id = e.plan_id
		JOIN training_cycles c ON c.id = e.cycle_id
		WHERE e.cycle_id = $1
		ORDER BY e.position`, cycleID)
	if err != nil {
		return nil, err
	}
	return scanCycleEntries(rows)
}

func scanCycleEntries(rows *sql.Rows) ([]cycleEntry, error) {
	defer rows.Close()
	items := make([]cycleEntry, 0)
	for rows.Next() {
		var item cycleEntry
		var reminderTime sql.NullString
		if err := rows.Scan(&item.ID, &item.CycleID, &item.PlanID, &item.ScheduledDate, &item.Completed, &reminderTime, &item.ReminderMessage, &item.Position, &item.PlanName, &item.CycleName); err != nil {
			return nil, err
		}
		if reminderTime.Valid {
			item.ReminderTime = &reminderTime.String
		}
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return items, nil
}

func (a *api) savePlan(w http.ResponseWriter, r *http.Request) {
	r.Body = http.MaxBytesReader(w, r.Body, 1<<20)
	var item trainingPlan
	decoder := json.NewDecoder(r.Body)
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&item); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	item.Name = strings.TrimSpace(item.Name)
	if !uuidPattern.MatchString(item.ID) || item.Name == "" || len(item.Name) > 100 || len(item.Exercises) > 50 {
		writeError(w, http.StatusBadRequest, "plan requires a UUID, a name up to 100 characters, and at most 50 exercises")
		return
	}
	seenIDs := make(map[string]struct{}, len(item.Exercises))
	for index := range item.Exercises {
		exercise := &item.Exercises[index]
		exercise.Name = strings.TrimSpace(exercise.Name)
		if !validTrainingSettings(exercise.WeightKg, exercise.RestSeconds) {
			writeError(w, http.StatusBadRequest, "planned weight or rest time is invalid")
			return
		}
		if !uuidPattern.MatchString(exercise.ID) || exercise.Name == "" || len(exercise.Name) > 100 || exercise.Sets < 1 || exercise.Sets > 100 || exercise.Reps < 1 || exercise.Reps > 1000 || len(exercise.BodyParts) == 0 || len(exercise.BodyParts) > 8 {
			writeError(w, http.StatusBadRequest, "each exercise requires a UUID, name, body part, and valid sets and reps")
			return
		}
		if _, exists := seenIDs[exercise.ID]; exists {
			writeError(w, http.StatusBadRequest, "exercise IDs must be unique within a plan")
			return
		}
		seenIDs[exercise.ID] = struct{}{}
		exercise.Position = index
		for partIndex := range exercise.BodyParts {
			exercise.BodyParts[partIndex] = strings.TrimSpace(exercise.BodyParts[partIndex])
			if exercise.BodyParts[partIndex] == "" || len(exercise.BodyParts[partIndex]) > 40 {
				writeError(w, http.StatusBadRequest, "body part names must be between 1 and 40 characters")
				return
			}
		}
	}

	tx, err := a.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not save plan")
		return
	}
	defer tx.Rollback()
	err = tx.QueryRowContext(r.Context(), `
		INSERT INTO training_plans (id, name)
		VALUES ($1, $2)
		ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name, updated_at = NOW()
		RETURNING created_at, updated_at`, item.ID, item.Name,
	).Scan(&item.CreatedAt, &item.UpdatedAt)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not save plan")
		return
	}
	if _, err := tx.ExecContext(r.Context(), `DELETE FROM plan_exercises WHERE plan_id = $1`, item.ID); err != nil {
		writeError(w, http.StatusInternalServerError, "could not replace plan exercises")
		return
	}
	for _, exercise := range item.Exercises {
		bodyParts, err := json.Marshal(exercise.BodyParts)
		if err != nil {
			writeError(w, http.StatusInternalServerError, "could not encode body parts")
			return
		}
		if _, err := tx.ExecContext(r.Context(), `
			INSERT INTO plan_exercises (id, plan_id, name, body_parts, sets, reps, position, weight_kg, rest_seconds)
			VALUES ($1, $2, $3, $4::jsonb, $5, $6, $7, $8, $9)`,
			exercise.ID, item.ID, exercise.Name, string(bodyParts), exercise.Sets, exercise.Reps, exercise.Position, exercise.WeightKg, exercise.RestSeconds,
		); err != nil {
			writeError(w, http.StatusInternalServerError, "could not save plan exercise")
			return
		}
	}
	if err := tx.Commit(); err != nil {
		writeError(w, http.StatusInternalServerError, "could not save plan")
		return
	}
	writeJSON(w, http.StatusOK, item)
}

func (a *api) listPlans(w http.ResponseWriter, r *http.Request) {
	rows, err := a.db.QueryContext(r.Context(), `
		SELECT id, name, created_at, updated_at
		FROM training_plans ORDER BY updated_at DESC`)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not list plans")
		return
	}
	items := make([]trainingPlan, 0)
	for rows.Next() {
		var item trainingPlan
		if err := rows.Scan(&item.ID, &item.Name, &item.CreatedAt, &item.UpdatedAt); err != nil {
			rows.Close()
			writeError(w, http.StatusInternalServerError, "could not read plans")
			return
		}
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		writeError(w, http.StatusInternalServerError, "could not read plans")
		return
	}
	if err := rows.Close(); err != nil {
		writeError(w, http.StatusInternalServerError, "could not read plans")
		return
	}

	for index := range items {
		exerciseRows, err := a.db.QueryContext(r.Context(), `
			SELECT id, name, body_parts, sets, reps, position, weight_kg, rest_seconds
			FROM plan_exercises WHERE plan_id = $1 ORDER BY position`, items[index].ID)
		if err != nil {
			writeError(w, http.StatusInternalServerError, "could not read plan exercises")
			return
		}
		items[index].Exercises = make([]planExercise, 0)
		for exerciseRows.Next() {
			var exercise planExercise
			var bodyParts []byte
			if err := exerciseRows.Scan(&exercise.ID, &exercise.Name, &bodyParts, &exercise.Sets, &exercise.Reps, &exercise.Position, &exercise.WeightKg, &exercise.RestSeconds); err != nil {
				exerciseRows.Close()
				writeError(w, http.StatusInternalServerError, "could not read plan exercises")
				return
			}
			if err := json.Unmarshal(bodyParts, &exercise.BodyParts); err != nil {
				exerciseRows.Close()
				writeError(w, http.StatusInternalServerError, "could not decode body parts")
				return
			}
			items[index].Exercises = append(items[index].Exercises, exercise)
		}
		if err := exerciseRows.Err(); err != nil {
			exerciseRows.Close()
			writeError(w, http.StatusInternalServerError, "could not read plan exercises")
			return
		}
		if err := exerciseRows.Close(); err != nil {
			writeError(w, http.StatusInternalServerError, "could not read plan exercises")
			return
		}
	}
	writeJSON(w, http.StatusOK, items)
}

func (a *api) health(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
	defer cancel()
	if err := a.db.PingContext(ctx); err != nil {
		writeError(w, http.StatusServiceUnavailable, "database unavailable")
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func (a *api) createWorkout(w http.ResponseWriter, r *http.Request) {
	r.Body = http.MaxBytesReader(w, r.Body, 1<<20)
	var item workout
	decoder := json.NewDecoder(r.Body)
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&item); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	if !uuidPattern.MatchString(item.ID) || item.StartedAt.IsZero() {
		writeError(w, http.StatusBadRequest, "id must be a UUID and started_at is required")
		return
	}
	if item.EndedAt != nil && item.EndedAt.Before(item.StartedAt) {
		writeError(w, http.StatusBadRequest, "ended_at must not be before started_at")
		return
	}

	err := a.db.QueryRowContext(r.Context(), `
		INSERT INTO workouts (id, started_at, ended_at, notes)
		VALUES ($1, $2, $3, $4)
		ON CONFLICT (id) DO UPDATE SET
			started_at = EXCLUDED.started_at,
			ended_at = EXCLUDED.ended_at,
			notes = EXCLUDED.notes,
			updated_at = NOW()
		RETURNING id, started_at, ended_at, notes, created_at, updated_at`,
		item.ID, item.StartedAt, item.EndedAt, item.Notes,
	).Scan(&item.ID, &item.StartedAt, &item.EndedAt, &item.Notes, &item.CreatedAt, &item.UpdatedAt)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not save workout")
		return
	}
	writeJSON(w, http.StatusOK, item)
}

func (a *api) listWorkouts(w http.ResponseWriter, r *http.Request) {
	limit := 100
	if rawLimit := r.URL.Query().Get("limit"); rawLimit != "" {
		parsed, err := strconv.Atoi(rawLimit)
		if err != nil || parsed < 1 || parsed > 500 {
			writeError(w, http.StatusBadRequest, "limit must be between 1 and 500")
			return
		}
		limit = parsed
	}

	rows, err := a.db.QueryContext(r.Context(), `
		SELECT id, started_at, ended_at, notes, created_at, updated_at
		FROM workouts ORDER BY started_at DESC LIMIT $1`, limit)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "could not list workouts")
		return
	}
	defer rows.Close()

	items := make([]workout, 0)
	for rows.Next() {
		var item workout
		var endedAt sql.NullTime
		if err := rows.Scan(&item.ID, &item.StartedAt, &endedAt, &item.Notes, &item.CreatedAt, &item.UpdatedAt); err != nil {
			writeError(w, http.StatusInternalServerError, "could not read workouts")
			return
		}
		if endedAt.Valid {
			item.EndedAt = &endedAt.Time
		}
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		writeError(w, http.StatusInternalServerError, "could not read workouts")
		return
	}
	writeJSON(w, http.StatusOK, items)
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	if err := json.NewEncoder(w).Encode(value); err != nil {
		log.Printf("write response: %v", err)
	}
}

func writeError(w http.ResponseWriter, status int, message string) {
	writeJSON(w, status, map[string]string{"error": message})
}

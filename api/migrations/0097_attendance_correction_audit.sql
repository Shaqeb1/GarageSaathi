-- Attendance history is the durable audit trail. Later entries for the same
-- employee/day must include a note explaining the correction.
CREATE TRIGGER employee_attendance_history_correction_reason BEFORE INSERT ON employee_attendance_history
WHEN EXISTS (
  SELECT 1 FROM employee_attendance_history h
  WHERE h.employee_id = NEW.employee_id AND h.business_date = NEW.business_date
)
BEGIN
  SELECT RAISE(ABORT, 'ATTENDANCE_CORRECTION_REASON_REQUIRED')
  WHERE length(trim(NEW.note)) = 0;
END;

CREATE TRIGGER employee_attendance_history_no_update BEFORE UPDATE ON employee_attendance_history
BEGIN SELECT RAISE(ABORT, 'ATTENDANCE_HISTORY_APPEND_ONLY'); END;
CREATE TRIGGER employee_attendance_history_no_delete BEFORE DELETE ON employee_attendance_history
BEGIN SELECT RAISE(ABORT, 'ATTENDANCE_HISTORY_APPEND_ONLY'); END;

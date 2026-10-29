ALTER TABLE "academic_batches" DROP CONSTRAINT "academic_batches_institution_id_fkey";

ALTER TABLE "audit_logs" DROP CONSTRAINT "audit_logs_actor_id_fkey";

ALTER TABLE "audit_logs" DROP CONSTRAINT "audit_logs_institution_id_fkey";

ALTER TABLE "companies" DROP CONSTRAINT "companies_institution_id_fkey";

ALTER TABLE "company_hr_contacts" DROP CONSTRAINT "company_hr_contacts_company_id_fkey";

ALTER TABLE "company_hr_contacts" DROP CONSTRAINT "company_hr_contacts_institution_id_fkey";

ALTER TABLE "company_locations" DROP CONSTRAINT "company_locations_company_id_fkey";

ALTER TABLE "company_locations" DROP CONSTRAINT "company_locations_institution_id_fkey";

ALTER TABLE "company_notes" DROP CONSTRAINT "company_notes_company_id_fkey";

ALTER TABLE "company_notes" DROP CONSTRAINT "company_notes_institution_id_fkey";

ALTER TABLE "company_relationship_history" DROP CONSTRAINT "company_relationship_history_company_id_fkey";

ALTER TABLE "company_relationship_history" DROP CONSTRAINT "company_relationship_history_institution_id_fkey";

ALTER TABLE "courses" DROP CONSTRAINT "courses_institution_id_fkey";

ALTER TABLE "departments" DROP CONSTRAINT "departments_institution_id_fkey";

ALTER TABLE "filter_presets" DROP CONSTRAINT "filter_presets_institution_id_fkey";

ALTER TABLE "filter_presets" DROP CONSTRAINT "filter_presets_user_id_fkey";

ALTER TABLE "password_resets" DROP CONSTRAINT "password_resets_user_id_fkey";

ALTER TABLE "placement_events" DROP CONSTRAINT "placement_events_company_id_fkey";

ALTER TABLE "placement_events" DROP CONSTRAINT "placement_events_institution_id_fkey";

ALTER TABLE "placement_events" DROP CONSTRAINT "placement_events_student_id_fkey";

ALTER TABLE "refresh_sessions" DROP CONSTRAINT "refresh_sessions_user_id_fkey";

ALTER TABLE "role_permissions" DROP CONSTRAINT "role_permissions_permission_id_fkey";

ALTER TABLE "role_permissions" DROP CONSTRAINT "role_permissions_role_id_fkey";

ALTER TABLE "student_academic_qualifications" DROP CONSTRAINT "student_academic_qualifications_institution_id_fkey";

ALTER TABLE "student_academic_qualifications" DROP CONSTRAINT "student_academic_qualifications_student_id_fkey";

ALTER TABLE "student_addresses" DROP CONSTRAINT "student_addresses_institution_id_fkey";

ALTER TABLE "student_addresses" DROP CONSTRAINT "student_addresses_student_id_fkey";

ALTER TABLE "student_backlogs" DROP CONSTRAINT "student_backlogs_institution_id_fkey";

ALTER TABLE "student_backlogs" DROP CONSTRAINT "student_backlogs_student_id_fkey";

ALTER TABLE "student_certifications" DROP CONSTRAINT "student_certifications_institution_id_fkey";

ALTER TABLE "student_certifications" DROP CONSTRAINT "student_certifications_student_id_fkey";

ALTER TABLE "student_contacts" DROP CONSTRAINT "student_contacts_institution_id_fkey";

ALTER TABLE "student_contacts" DROP CONSTRAINT "student_contacts_student_id_fkey";

ALTER TABLE "student_documents" DROP CONSTRAINT "student_documents_institution_id_fkey";

ALTER TABLE "student_documents" DROP CONSTRAINT "student_documents_student_id_fkey";

ALTER TABLE "student_guardians" DROP CONSTRAINT "student_guardians_institution_id_fkey";

ALTER TABLE "student_guardians" DROP CONSTRAINT "student_guardians_student_id_fkey";

ALTER TABLE "student_internships" DROP CONSTRAINT "student_internships_institution_id_fkey";

ALTER TABLE "student_internships" DROP CONSTRAINT "student_internships_student_id_fkey";

ALTER TABLE "student_projects" DROP CONSTRAINT "student_projects_institution_id_fkey";

ALTER TABLE "student_projects" DROP CONSTRAINT "student_projects_student_id_fkey";

ALTER TABLE "student_semesters" DROP CONSTRAINT "student_semesters_institution_id_fkey";

ALTER TABLE "student_semesters" DROP CONSTRAINT "student_semesters_student_id_fkey";

ALTER TABLE "student_skills" DROP CONSTRAINT "student_skills_institution_id_fkey";

ALTER TABLE "student_skills" DROP CONSTRAINT "student_skills_student_id_fkey";

ALTER TABLE "students" DROP CONSTRAINT "students_batch_id_fkey";

ALTER TABLE "students" DROP CONSTRAINT "students_course_id_fkey";

ALTER TABLE "students" DROP CONSTRAINT "students_department_id_fkey";

ALTER TABLE "students" DROP CONSTRAINT "students_institution_id_fkey";

ALTER TABLE "students" DROP CONSTRAINT "students_user_id_fkey";

ALTER TABLE "user_role_assignments" DROP CONSTRAINT "user_role_assignments_role_id_fkey";

ALTER TABLE "user_role_assignments" DROP CONSTRAINT "user_role_assignments_user_id_fkey";

ALTER TABLE "users" DROP CONSTRAINT "users_institution_id_fkey";

ALTER TABLE student_academic_qualifications RENAME TO student_qualifications;

ALTER TABLE "institutions" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "permissions" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "roles" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "academic_batches" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "academic_batches" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "companies" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "companies" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "courses" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "courses" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "departments" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "departments" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "role_permissions" ALTER COLUMN "role_id" TYPE UUID USING "role_id"::uuid;

ALTER TABLE "role_permissions" ALTER COLUMN "permission_id" TYPE UUID USING "permission_id"::uuid;

ALTER TABLE "users" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "users" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "audit_logs" ALTER COLUMN "actor_id" TYPE UUID USING "actor_id"::uuid;

ALTER TABLE "audit_logs" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "audit_logs" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "company_hr_contacts" ALTER COLUMN "company_id" TYPE UUID USING "company_id"::uuid;

ALTER TABLE "company_hr_contacts" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "company_hr_contacts" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "company_locations" ALTER COLUMN "company_id" TYPE UUID USING "company_id"::uuid;

ALTER TABLE "company_locations" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "company_locations" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "company_notes" ALTER COLUMN "company_id" TYPE UUID USING "company_id"::uuid;

ALTER TABLE "company_notes" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "company_notes" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "company_relationship_history" ALTER COLUMN "company_id" TYPE UUID USING "company_id"::uuid;

ALTER TABLE "company_relationship_history" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "company_relationship_history" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "filter_presets" ALTER COLUMN "user_id" TYPE UUID USING "user_id"::uuid;

ALTER TABLE "filter_presets" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "filter_presets" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "password_resets" ALTER COLUMN "user_id" TYPE UUID USING "user_id"::uuid;

ALTER TABLE "password_resets" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "refresh_sessions" ALTER COLUMN "user_id" TYPE UUID USING "user_id"::uuid;

ALTER TABLE "refresh_sessions" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "user_role_assignments" ALTER COLUMN "user_id" TYPE UUID USING "user_id"::uuid;

ALTER TABLE "user_role_assignments" ALTER COLUMN "role_id" TYPE UUID USING "role_id"::uuid;

ALTER TABLE "students" ALTER COLUMN "user_id" TYPE UUID USING "user_id"::uuid;

ALTER TABLE "students" ALTER COLUMN "department_id" TYPE UUID USING "department_id"::uuid;

ALTER TABLE "students" ALTER COLUMN "course_id" TYPE UUID USING "course_id"::uuid;

ALTER TABLE "students" ALTER COLUMN "batch_id" TYPE UUID USING "batch_id"::uuid;

ALTER TABLE "students" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "students" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "students" ADD COLUMN student_code VARCHAR(40);

ALTER TABLE "students" ADD COLUMN admission_number VARCHAR(60);

ALTER TABLE "students" ADD COLUMN first_name VARCHAR(100);

ALTER TABLE "students" ADD COLUMN middle_name VARCHAR(100);

ALTER TABLE "students" ADD COLUMN last_name VARCHAR(100);

ALTER TABLE "students" ADD COLUMN preferred_name VARCHAR(100);

ALTER TABLE "students" ADD COLUMN gender VARCHAR(40);

ALTER TABLE "students" ADD COLUMN profile_photo_reference VARCHAR(80);

ALTER TABLE "students" ADD COLUMN nationality VARCHAR(80);

ALTER TABLE "students" ADD COLUMN admission_category VARCHAR(80);

ALTER TABLE "students" ADD COLUMN admission_mode VARCHAR(40);

ALTER TABLE "students" ADD COLUMN transfer_status VARCHAR(40);

ALTER TABLE "students" ADD COLUMN enrollment_status VARCHAR(40);

ALTER TABLE "students" ADD COLUMN profile_verification_status VARCHAR(20);

ALTER TABLE "students" ADD COLUMN date_of_birth DATE;

ALTER TABLE "students" ADD COLUMN admission_year INTEGER;

ALTER TABLE "students" ADD COLUMN expected_graduation_year INTEGER;

ALTER TABLE "students" ADD COLUMN actual_graduation_date DATE;

ALTER TABLE "students" ADD COLUMN lateral_entry_flag BOOLEAN;

ALTER TABLE "students" ADD COLUMN verified_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "students" ADD COLUMN archived_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "students" ADD COLUMN record_version INTEGER;

ALTER TABLE "students" ADD COLUMN campus_id UUID;

ALTER TABLE "students" ADD COLUMN specialization_id UUID;

ALTER TABLE "students" ADD COLUMN created_by UUID;

ALTER TABLE "students" ADD COLUMN updated_by UUID;

ALTER TABLE "students" ADD COLUMN verified_by UUID;

ALTER TABLE "placement_events" ALTER COLUMN "student_id" TYPE UUID USING "student_id"::uuid;

ALTER TABLE "placement_events" ALTER COLUMN "company_id" TYPE UUID USING "company_id"::uuid;

ALTER TABLE "placement_events" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "placement_events" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "student_addresses" ALTER COLUMN "student_id" TYPE UUID USING "student_id"::uuid;

ALTER TABLE "student_addresses" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "student_addresses" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "student_addresses" ADD COLUMN address_type VARCHAR(30);

ALTER TABLE "student_addresses" ADD COLUMN line1 VARCHAR(250);

ALTER TABLE "student_addresses" ADD COLUMN line2 VARCHAR(250);

ALTER TABLE "student_addresses" ADD COLUMN city VARCHAR(100);

ALTER TABLE "student_addresses" ADD COLUMN state VARCHAR(100);

ALTER TABLE "student_addresses" ADD COLUMN country VARCHAR(100);

ALTER TABLE "student_addresses" ADD COLUMN postal_code VARCHAR(20);

ALTER TABLE "student_addresses" ADD COLUMN latitude NUMERIC(10, 7);

ALTER TABLE "student_addresses" ADD COLUMN longitude NUMERIC(10, 7);

ALTER TABLE "student_addresses" ADD COLUMN verified_by UUID;

ALTER TABLE "student_addresses" ADD COLUMN verified_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_addresses" ADD COLUMN record_version INTEGER;

ALTER TABLE "student_addresses" ADD COLUMN archived_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_backlogs" ALTER COLUMN "student_id" TYPE UUID USING "student_id"::uuid;

ALTER TABLE "student_backlogs" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "student_backlogs" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "student_contacts" ALTER COLUMN "student_id" TYPE UUID USING "student_id"::uuid;

ALTER TABLE "student_contacts" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "student_contacts" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "student_contacts" ADD COLUMN contact_type VARCHAR(20);

ALTER TABLE "student_contacts" ADD COLUMN label VARCHAR(60);

ALTER TABLE "student_contacts" ADD COLUMN value VARCHAR(254);

ALTER TABLE "student_contacts" ADD COLUMN is_primary BOOLEAN;

ALTER TABLE "student_contacts" ADD COLUMN privacy VARCHAR(20);

ALTER TABLE "student_contacts" ADD COLUMN verified_by UUID;

ALTER TABLE "student_contacts" ADD COLUMN verified_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_contacts" ADD COLUMN record_version INTEGER;

ALTER TABLE "student_contacts" ADD COLUMN archived_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_documents" ALTER COLUMN "student_id" TYPE UUID USING "student_id"::uuid;

ALTER TABLE "student_documents" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "student_documents" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "student_documents" ADD COLUMN mime_type VARCHAR(100);

ALTER TABLE "student_documents" ADD COLUMN size_bytes INTEGER;

ALTER TABLE "student_documents" ADD COLUMN checksum VARCHAR(64);

ALTER TABLE "student_documents" ADD COLUMN restricted BOOLEAN;

ALTER TABLE "student_documents" ADD COLUMN record_version INTEGER;

ALTER TABLE "student_documents" ADD COLUMN archived_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_documents" ADD COLUMN scan_status VARCHAR(30);

ALTER TABLE "student_documents" ADD COLUMN document_type_code VARCHAR(60);

ALTER TABLE "student_documents" ADD COLUMN document_type_id UUID;

ALTER TABLE "student_documents" ADD COLUMN uploaded_by UUID;

ALTER TABLE "student_guardians" ALTER COLUMN "student_id" TYPE UUID USING "student_id"::uuid;

ALTER TABLE "student_guardians" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "student_guardians" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "student_guardians" ADD COLUMN relationship VARCHAR(40);

ALTER TABLE "student_guardians" ADD COLUMN name VARCHAR(160);

ALTER TABLE "student_guardians" ADD COLUMN occupation VARCHAR(120);

ALTER TABLE "student_guardians" ADD COLUMN employer VARCHAR(160);

ALTER TABLE "student_guardians" ADD COLUMN phone VARCHAR(30);

ALTER TABLE "student_guardians" ADD COLUMN alternate_phone VARCHAR(30);

ALTER TABLE "student_guardians" ADD COLUMN email VARCHAR(254);

ALTER TABLE "student_guardians" ADD COLUMN is_primary BOOLEAN;

ALTER TABLE "student_guardians" ADD COLUMN is_emergency BOOLEAN;

ALTER TABLE "student_guardians" ADD COLUMN verified_by UUID;

ALTER TABLE "student_guardians" ADD COLUMN verified_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_guardians" ADD COLUMN record_version INTEGER;

ALTER TABLE "student_guardians" ADD COLUMN archived_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_internships" ALTER COLUMN "student_id" TYPE UUID USING "student_id"::uuid;

ALTER TABLE "student_internships" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "student_internships" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "student_internships" ADD COLUMN employer VARCHAR(180);

ALTER TABLE "student_internships" ADD COLUMN position VARCHAR(150);

ALTER TABLE "student_internships" ADD COLUMN start_date DATE;

ALTER TABLE "student_internships" ADD COLUMN end_date DATE;

ALTER TABLE "student_internships" ADD COLUMN work_mode VARCHAR(30);

ALTER TABLE "student_internships" ADD COLUMN responsibilities TEXT;

ALTER TABLE "student_internships" ADD COLUMN supervisor_name VARCHAR(150);

ALTER TABLE "student_internships" ADD COLUMN supervisor_contact VARCHAR(254);

ALTER TABLE "student_internships" ADD COLUMN outcome TEXT;

ALTER TABLE "student_internships" ADD COLUMN verified_by UUID;

ALTER TABLE "student_internships" ADD COLUMN verified_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_internships" ADD COLUMN record_version INTEGER;

ALTER TABLE "student_internships" ADD COLUMN archived_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_projects" ALTER COLUMN "student_id" TYPE UUID USING "student_id"::uuid;

ALTER TABLE "student_projects" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "student_projects" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "student_projects" ADD COLUMN title VARCHAR(200);

ALTER TABLE "student_projects" ADD COLUMN description TEXT;

ALTER TABLE "student_projects" ADD COLUMN technologies VARCHAR(500);

ALTER TABLE "student_projects" ADD COLUMN project_type VARCHAR(50);

ALTER TABLE "student_projects" ADD COLUMN start_date DATE;

ALTER TABLE "student_projects" ADD COLUMN end_date DATE;

ALTER TABLE "student_projects" ADD COLUMN team_size INTEGER;

ALTER TABLE "student_projects" ADD COLUMN contribution TEXT;

ALTER TABLE "student_projects" ADD COLUMN repository_url VARCHAR(500);

ALTER TABLE "student_projects" ADD COLUMN demo_url VARCHAR(500);

ALTER TABLE "student_projects" ADD COLUMN outcomes TEXT;

ALTER TABLE "student_projects" ADD COLUMN verified_by UUID;

ALTER TABLE "student_projects" ADD COLUMN verified_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_projects" ADD COLUMN record_version INTEGER;

ALTER TABLE "student_projects" ADD COLUMN archived_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_qualifications" ALTER COLUMN "student_id" TYPE UUID USING "student_id"::uuid;

ALTER TABLE "student_qualifications" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "student_qualifications" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "student_qualifications" ADD COLUMN qualification_type VARCHAR(30);

ALTER TABLE "student_qualifications" ADD COLUMN education_level VARCHAR(40);

ALTER TABLE "student_qualifications" ADD COLUMN board_or_university VARCHAR(180);

ALTER TABLE "student_qualifications" ADD COLUMN institution_name VARCHAR(200);

ALTER TABLE "student_qualifications" ADD COLUMN stream VARCHAR(100);

ALTER TABLE "student_qualifications" ADD COLUMN specialization VARCHAR(120);

ALTER TABLE "student_qualifications" ADD COLUMN roll_number VARCHAR(60);

ALTER TABLE "student_qualifications" ADD COLUMN start_year INTEGER;

ALTER TABLE "student_qualifications" ADD COLUMN passing_year INTEGER;

ALTER TABLE "student_qualifications" ADD COLUMN result_status VARCHAR(30);

ALTER TABLE "student_qualifications" ADD COLUMN marks_obtained NUMERIC(10, 2);

ALTER TABLE "student_qualifications" ADD COLUMN maximum_marks NUMERIC(10, 2);

ALTER TABLE "student_qualifications" ADD COLUMN percentage NUMERIC(6, 3);

ALTER TABLE "student_qualifications" ADD COLUMN grade VARCHAR(20);

ALTER TABLE "student_qualifications" ADD COLUMN cgpa NUMERIC(6, 3);

ALTER TABLE "student_qualifications" ADD COLUMN cgpa_scale NUMERIC(6, 3);

ALTER TABLE "student_qualifications" ADD COLUMN number_of_attempts INTEGER;

ALTER TABLE "student_qualifications" ADD COLUMN education_gap_months INTEGER;

ALTER TABLE "student_qualifications" ADD COLUMN remarks TEXT;

ALTER TABLE "student_qualifications" ADD COLUMN verified_by UUID;

ALTER TABLE "student_qualifications" ADD COLUMN verified_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_qualifications" ADD COLUMN record_version INTEGER;

ALTER TABLE "student_qualifications" ADD COLUMN archived_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_qualifications" ADD COLUMN grading_scheme_id UUID;

ALTER TABLE "student_skills" ALTER COLUMN "student_id" TYPE UUID USING "student_id"::uuid;

ALTER TABLE "student_skills" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "student_skills" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "student_skills" ADD COLUMN name VARCHAR(120);

ALTER TABLE "student_skills" ADD COLUMN category VARCHAR(80);

ALTER TABLE "student_skills" ADD COLUMN proficiency VARCHAR(30);

ALTER TABLE "student_skills" ADD COLUMN experience_months INTEGER;

ALTER TABLE "student_skills" ADD COLUMN evidence_url VARCHAR(500);

ALTER TABLE "student_skills" ADD COLUMN last_practiced_at DATE;

ALTER TABLE "student_skills" ADD COLUMN verified_by UUID;

ALTER TABLE "student_skills" ADD COLUMN verified_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_skills" ADD COLUMN record_version INTEGER;

ALTER TABLE "student_skills" ADD COLUMN archived_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_skills" ADD COLUMN skill_catalog_id UUID;

ALTER TABLE "student_certifications" ALTER COLUMN "student_id" TYPE UUID USING "student_id"::uuid;

ALTER TABLE "student_certifications" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "student_certifications" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "student_certifications" ADD COLUMN title VARCHAR(200);

ALTER TABLE "student_certifications" ADD COLUMN issuer VARCHAR(180);

ALTER TABLE "student_certifications" ADD COLUMN issue_date DATE;

ALTER TABLE "student_certifications" ADD COLUMN expiry_date DATE;

ALTER TABLE "student_certifications" ADD COLUMN credential_id VARCHAR(150);

ALTER TABLE "student_certifications" ADD COLUMN verification_url VARCHAR(500);

ALTER TABLE "student_certifications" ADD COLUMN verified_by UUID;

ALTER TABLE "student_certifications" ADD COLUMN verified_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_certifications" ADD COLUMN record_version INTEGER;

ALTER TABLE "student_certifications" ADD COLUMN archived_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_certifications" ADD COLUMN evidence_document_id UUID;

ALTER TABLE "student_semesters" ALTER COLUMN "student_id" TYPE UUID USING "student_id"::uuid;

ALTER TABLE "student_semesters" ALTER COLUMN "sgpa" TYPE NUMERIC(6, 3);

ALTER TABLE "student_semesters" ALTER COLUMN "cgpa" TYPE NUMERIC(6, 3);

ALTER TABLE "student_semesters" ALTER COLUMN "total_credits" TYPE NUMERIC(8, 2);

ALTER TABLE "student_semesters" ALTER COLUMN "earned_credits" TYPE NUMERIC(8, 2);

ALTER TABLE "student_semesters" ALTER COLUMN "institution_id" TYPE UUID USING "institution_id"::uuid;

ALTER TABLE "student_semesters" ALTER COLUMN "id" TYPE UUID USING "id"::uuid;

ALTER TABLE "student_semesters" ADD COLUMN verified_by UUID;

ALTER TABLE "student_semesters" ADD COLUMN verified_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_semesters" ADD COLUMN record_version INTEGER;

ALTER TABLE "student_semesters" ADD COLUMN archived_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_semesters" ADD COLUMN result_status VARCHAR(30);

ALTER TABLE "student_semesters" ADD COLUMN result_date DATE;

ALTER TABLE "student_semesters" ADD COLUMN attempted_credits NUMERIC(7, 2);

ALTER TABLE "student_semesters" ADD COLUMN remarks TEXT;

ALTER TABLE "student_semesters" ADD COLUMN degree_enrollment_id UUID;

ALTER TABLE "student_semesters" ADD COLUMN grading_scheme_id UUID;

ALTER TABLE student_semesters DROP CONSTRAINT "student_semesters_cgpa_check";

ALTER TABLE student_semesters DROP CONSTRAINT "student_semesters_sgpa_check";

CREATE TABLE campuses (
	name VARCHAR(160) NOT NULL, 
	code VARCHAR(40) NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (institution_id, code), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_campuses_institution_id ON campuses (institution_id);

CREATE TABLE document_types (
	code VARCHAR(60) NOT NULL, 
	name VARCHAR(180) NOT NULL, 
	restricted BOOLEAN NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (institution_id, code), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_document_types_institution_id ON document_types (institution_id);

CREATE TABLE grading_schemes (
	name VARCHAR(160) NOT NULL, 
	scale NUMERIC(6, 3) NOT NULL, 
	attempt_policy VARCHAR(20) NOT NULL, 
	percentage_multiplier NUMERIC(8, 4), 
	percentage_offset NUMERIC(8, 4), 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	CHECK (scale > 0 AND scale <= 100), 
	CHECK (attempt_policy IN ('latest','best')), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_grading_schemes_institution_id ON grading_schemes (institution_id);

CREATE TABLE skill_catalog (
	name VARCHAR(120) NOT NULL, 
	category VARCHAR(80) NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (institution_id, name, category), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_skill_catalog_institution_id ON skill_catalog (institution_id);

CREATE TABLE student_field_permissions (
	role VARCHAR(50) NOT NULL, 
	section VARCHAR(60) NOT NULL, 
	field VARCHAR(80) NOT NULL, 
	can_edit BOOLEAN NOT NULL, 
	privacy VARCHAR(20) NOT NULL, 
	mask_for_student BOOLEAN NOT NULL, 
	can_read_file BOOLEAN NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (institution_id, role, section, field), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_field_permissions_institution_id ON student_field_permissions (institution_id);

CREATE TABLE recruitment_drives (
	company_id UUID NOT NULL, 
	title VARCHAR(200) NOT NULL, 
	scheduled_at TIMESTAMP WITH TIME ZONE, 
	status VARCHAR(30) NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(company_id) REFERENCES companies (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_recruitment_drives_institution_id ON recruitment_drives (institution_id);

CREATE TABLE specializations (
	course_id UUID NOT NULL, 
	name VARCHAR(160) NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(course_id) REFERENCES courses (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_specializations_institution_id ON specializations (institution_id);

CREATE TABLE student_import_jobs (
	actor_id UUID NOT NULL, 
	digest VARCHAR(64) NOT NULL, 
	status VARCHAR(30) NOT NULL, 
	partial_success BOOLEAN NOT NULL, 
	rows JSON NOT NULL, 
	errors JSON NOT NULL, 
	summary JSON NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (institution_id, actor_id, digest, partial_success), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_import_jobs_institution_id ON student_import_jobs (institution_id);

CREATE TABLE drive_job_roles (
	drive_id UUID NOT NULL, 
	title VARCHAR(200) NOT NULL, 
	annual_ctc NUMERIC(14, 2), 
	location VARCHAR(200), 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(drive_id) REFERENCES recruitment_drives (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_drive_job_roles_institution_id ON drive_job_roles (institution_id);

CREATE TABLE drive_eligibility_rules (
	job_role_id UUID NOT NULL, 
	version INTEGER NOT NULL, 
	expression JSON NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (job_role_id, version), 
	FOREIGN KEY(job_role_id) REFERENCES drive_job_roles (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_drive_eligibility_rules_institution_id ON drive_eligibility_rules (institution_id);

CREATE TABLE interview_rounds (
	job_role_id UUID NOT NULL, 
	name VARCHAR(120) NOT NULL, 
	sequence INTEGER NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(job_role_id) REFERENCES drive_job_roles (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_interview_rounds_institution_id ON interview_rounds (institution_id);

CREATE TABLE student_achievements (
	title VARCHAR(200), 
	awarded_by VARCHAR(180), 
	awarded_at DATE, 
	description TEXT, 
	verification VARCHAR(20) NOT NULL, 
	verified_by UUID, 
	verified_at TIMESTAMP WITH TIME ZONE, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(verified_by) REFERENCES users (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_achievements_student_id ON student_achievements (student_id);

CREATE INDEX ix_student_achievements_institution_id ON student_achievements (institution_id);

CREATE TABLE student_applications (
	job_role_id UUID NOT NULL, 
	status VARCHAR(30) NOT NULL, 
	applied_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (student_id, job_role_id), 
	FOREIGN KEY(job_role_id) REFERENCES drive_job_roles (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_applications_student_id ON student_applications (student_id);

CREATE INDEX ix_student_applications_institution_id ON student_applications (institution_id);

CREATE TABLE student_change_history (
	actor_id UUID NOT NULL, 
	section VARCHAR(60) NOT NULL, 
	entity_id UUID NOT NULL, 
	action VARCHAR(40) NOT NULL, 
	before_values JSON NOT NULL, 
	after_values JSON NOT NULL, 
	correlation_id VARCHAR(36) NOT NULL, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_change_history_student_id ON student_change_history (student_id);

CREATE INDEX ix_student_change_history_institution_id ON student_change_history (institution_id);

CREATE TABLE student_degree_enrollments (
	university VARCHAR(180) NOT NULL, 
	course_id UUID, 
	specialization_id UUID, 
	grading_scheme_id UUID NOT NULL, 
	start_year INTEGER NOT NULL, 
	expected_end_year INTEGER NOT NULL, 
	semester_count INTEGER NOT NULL, 
	entry_semester INTEGER NOT NULL, 
	status VARCHAR(30) NOT NULL, 
	verification VARCHAR(20) NOT NULL, 
	verified_by UUID, 
	verified_at TIMESTAMP WITH TIME ZONE, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	CHECK (semester_count BETWEEN 1 AND 20 AND entry_semester BETWEEN 1 AND semester_count), 
	CHECK (expected_end_year >= start_year), 
	FOREIGN KEY(course_id) REFERENCES courses (id), 
	FOREIGN KEY(specialization_id) REFERENCES specializations (id), 
	FOREIGN KEY(grading_scheme_id) REFERENCES grading_schemes (id), 
	FOREIGN KEY(verified_by) REFERENCES users (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_degree_enrollments_student_id ON student_degree_enrollments (student_id);

CREATE INDEX ix_student_degree_enrollments_institution_id ON student_degree_enrollments (institution_id);

CREATE TABLE student_edit_requests (
	section VARCHAR(60) NOT NULL, 
	field VARCHAR(80) NOT NULL, 
	record_id UUID, 
	proposed_value JSON NOT NULL, 
	reason TEXT NOT NULL, 
	status VARCHAR(20) NOT NULL, 
	requested_by UUID NOT NULL, 
	reviewed_by UUID, 
	reviewed_at TIMESTAMP WITH TIME ZONE, 
	review_notes TEXT, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(requested_by) REFERENCES users (id), 
	FOREIGN KEY(reviewed_by) REFERENCES users (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_edit_requests_institution_id ON student_edit_requests (institution_id);

CREATE INDEX ix_student_edit_requests_student_id ON student_edit_requests (student_id);

CREATE TABLE student_emergency_contacts (
	name VARCHAR(160) NOT NULL, 
	relationship VARCHAR(50) NOT NULL, 
	phone VARCHAR(30) NOT NULL, 
	alternate_phone VARCHAR(30), 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_emergency_contacts_student_id ON student_emergency_contacts (student_id);

CREATE INDEX ix_student_emergency_contacts_institution_id ON student_emergency_contacts (institution_id);

CREATE TABLE student_extracurricular_activities (
	title VARCHAR(200), 
	organization VARCHAR(180), 
	start_date DATE, 
	end_date DATE, 
	description TEXT, 
	verification VARCHAR(20) NOT NULL, 
	verified_by UUID, 
	verified_at TIMESTAMP WITH TIME ZONE, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(verified_by) REFERENCES users (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_extracurricular_activities_student_id ON student_extracurricular_activities (student_id);

CREATE INDEX ix_student_extracurricular_activities_institution_id ON student_extracurricular_activities (institution_id);

CREATE TABLE student_languages (
	language VARCHAR(80), 
	proficiency VARCHAR(40), 
	can_read BOOLEAN, 
	can_write BOOLEAN, 
	can_speak BOOLEAN, 
	verification VARCHAR(20) NOT NULL, 
	verified_by UUID, 
	verified_at TIMESTAMP WITH TIME ZONE, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(verified_by) REFERENCES users (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_languages_student_id ON student_languages (student_id);

CREATE INDEX ix_student_languages_institution_id ON student_languages (institution_id);

CREATE TABLE student_training (
	title VARCHAR(200), 
	provider VARCHAR(180), 
	start_date DATE, 
	end_date DATE, 
	hours NUMERIC(7, 2), 
	assessment_score NUMERIC(6, 2), 
	outcome TEXT, 
	verification VARCHAR(20) NOT NULL, 
	verified_by UUID, 
	verified_at TIMESTAMP WITH TIME ZONE, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(verified_by) REFERENCES users (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_training_institution_id ON student_training (institution_id);

CREATE INDEX ix_student_training_student_id ON student_training (student_id);

CREATE TABLE student_work_experience (
	employer VARCHAR(180), 
	position VARCHAR(150), 
	start_date DATE, 
	end_date DATE, 
	responsibilities TEXT, 
	verification VARCHAR(20) NOT NULL, 
	verified_by UUID, 
	verified_at TIMESTAMP WITH TIME ZONE, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(verified_by) REFERENCES users (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_work_experience_student_id ON student_work_experience (student_id);

CREATE INDEX ix_student_work_experience_institution_id ON student_work_experience (institution_id);

CREATE TABLE application_status_events (
	application_id UUID NOT NULL, 
	status VARCHAR(30) NOT NULL, 
	actor_id UUID, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(application_id) REFERENCES student_applications (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_application_status_events_institution_id ON application_status_events (institution_id);

CREATE TABLE document_access_logs (
	document_id UUID NOT NULL, 
	actor_id UUID NOT NULL, 
	action VARCHAR(30) NOT NULL, 
	allowed BOOLEAN NOT NULL, 
	correlation_id VARCHAR(36) NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(document_id) REFERENCES student_documents (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_document_access_logs_institution_id ON document_access_logs (institution_id);

CREATE TABLE document_verifications (
	document_id UUID NOT NULL, 
	version_number INTEGER NOT NULL, 
	status VARCHAR(20) NOT NULL, 
	actor_id UUID NOT NULL, 
	remarks TEXT, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(document_id) REFERENCES student_documents (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_document_verifications_institution_id ON document_verifications (institution_id);

CREATE TABLE document_versions (
	document_id UUID NOT NULL, 
	version_number INTEGER NOT NULL, 
	storage_key VARCHAR(80) NOT NULL, 
	checksum VARCHAR(64) NOT NULL, 
	size_bytes INTEGER NOT NULL, 
	uploaded_by UUID NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (document_id, version_number), 
	FOREIGN KEY(document_id) REFERENCES student_documents (id), 
	FOREIGN KEY(uploaded_by) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_document_versions_document_id ON document_versions (document_id);

CREATE INDEX ix_document_versions_institution_id ON document_versions (institution_id);

CREATE TABLE student_academic_summaries (
	degree_enrollment_id UUID NOT NULL, 
	cgpa NUMERIC(6, 3), 
	attempted_credits NUMERIC(8, 2) NOT NULL, 
	earned_credits NUMERIC(8, 2) NOT NULL, 
	active_backlogs INTEGER NOT NULL, 
	historical_backlogs INTEGER NOT NULL, 
	computed_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (degree_enrollment_id), 
	FOREIGN KEY(degree_enrollment_id) REFERENCES student_degree_enrollments (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_academic_summaries_student_id ON student_academic_summaries (student_id);

CREATE INDEX ix_student_academic_summaries_institution_id ON student_academic_summaries (institution_id);

CREATE TABLE student_assessments (
	application_id UUID NOT NULL, 
	title VARCHAR(160) NOT NULL, 
	score NUMERIC(8, 3), 
	maximum_score NUMERIC(8, 3) NOT NULL, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(application_id) REFERENCES student_applications (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_assessments_student_id ON student_assessments (student_id);

CREATE INDEX ix_student_assessments_institution_id ON student_assessments (institution_id);

CREATE TABLE student_eligibility_evaluations (
	rule_id UUID NOT NULL, 
	outcome VARCHAR(30) NOT NULL, 
	reasons JSON NOT NULL, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(rule_id) REFERENCES drive_eligibility_rules (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_eligibility_evaluations_student_id ON student_eligibility_evaluations (student_id);

CREATE INDEX ix_student_eligibility_evaluations_institution_id ON student_eligibility_evaluations (institution_id);

CREATE TABLE student_interviews (
	application_id UUID NOT NULL, 
	round_id UUID NOT NULL, 
	scheduled_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	rescheduled_from_id UUID, 
	result VARCHAR(30), 
	feedback VARCHAR(2000), 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(application_id) REFERENCES student_applications (id), 
	FOREIGN KEY(round_id) REFERENCES interview_rounds (id), 
	FOREIGN KEY(rescheduled_from_id) REFERENCES student_interviews (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_interviews_institution_id ON student_interviews (institution_id);

CREATE INDEX ix_student_interviews_student_id ON student_interviews (student_id);

CREATE TABLE student_offers (
	application_id UUID NOT NULL, 
	annual_ctc NUMERIC(14, 2) NOT NULL, 
	offered_at DATE NOT NULL, 
	currency VARCHAR(3) NOT NULL, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(application_id) REFERENCES student_applications (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_offers_student_id ON student_offers (student_id);

CREATE INDEX ix_student_offers_institution_id ON student_offers (institution_id);

CREATE TABLE student_project_members (
	project_id UUID NOT NULL, 
	member_student_id UUID, 
	member_name VARCHAR(160) NOT NULL, 
	contribution TEXT NOT NULL, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(project_id) REFERENCES student_projects (id), 
	FOREIGN KEY(member_student_id) REFERENCES students (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_project_members_student_id ON student_project_members (student_id);

CREATE INDEX ix_student_project_members_institution_id ON student_project_members (institution_id);

CREATE TABLE interview_attendance (
	interview_id UUID NOT NULL, 
	status VARCHAR(30) NOT NULL, 
	recorded_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (interview_id), 
	FOREIGN KEY(interview_id) REFERENCES student_interviews (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_interview_attendance_institution_id ON interview_attendance (institution_id);

CREATE TABLE student_joining_status (
	offer_id UUID NOT NULL, 
	status VARCHAR(30) NOT NULL, 
	joining_date DATE, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(offer_id) REFERENCES student_offers (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_joining_status_institution_id ON student_joining_status (institution_id);

CREATE INDEX ix_student_joining_status_student_id ON student_joining_status (student_id);

CREATE TABLE student_offer_decisions (
	offer_id UUID NOT NULL, 
	decision VARCHAR(30) NOT NULL, 
	decided_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(offer_id) REFERENCES student_offers (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_offer_decisions_institution_id ON student_offer_decisions (institution_id);

CREATE INDEX ix_student_offer_decisions_student_id ON student_offer_decisions (student_id);

CREATE TABLE student_subjects (
	semester_id UUID NOT NULL, 
	subject_code VARCHAR(50) NOT NULL, 
	subject_name VARCHAR(180) NOT NULL, 
	category VARCHAR(60) NOT NULL, 
	credits NUMERIC(6, 2) NOT NULL, 
	maximum_internal_marks NUMERIC(8, 2) NOT NULL, 
	maximum_external_marks NUMERIC(8, 2) NOT NULL, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (semester_id, subject_code), 
	CHECK (credits > 0 AND maximum_internal_marks >= 0 AND maximum_external_marks >= 0), 
	FOREIGN KEY(semester_id) REFERENCES student_semesters (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_subjects_institution_id ON student_subjects (institution_id);

CREATE INDEX ix_student_subjects_student_id ON student_subjects (student_id);

CREATE TABLE student_subject_attempts (
	subject_id UUID NOT NULL, 
	attempt_number INTEGER NOT NULL, 
	exam_type VARCHAR(30) NOT NULL, 
	exam_date DATE NOT NULL, 
	internal_marks NUMERIC(8, 2) NOT NULL, 
	external_marks NUMERIC(8, 2) NOT NULL, 
	grade VARCHAR(20) NOT NULL, 
	grade_points NUMERIC(6, 3) NOT NULL, 
	result_status VARCHAR(20) NOT NULL, 
	verification VARCHAR(20) NOT NULL, 
	verified_by UUID, 
	verified_at TIMESTAMP WITH TIME ZONE, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (subject_id, attempt_number), 
	CHECK (attempt_number > 0 AND internal_marks >= 0 AND external_marks >= 0 AND grade_points >= 0), 
	CHECK (result_status IN ('passed','failed','absent','withheld')), 
	FOREIGN KEY(subject_id) REFERENCES student_subjects (id), 
	FOREIGN KEY(verified_by) REFERENCES users (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_subject_attempts_student_id ON student_subject_attempts (student_id);

CREATE INDEX ix_student_subject_attempts_subject_id ON student_subject_attempts (subject_id);

CREATE INDEX ix_student_subject_attempts_institution_id ON student_subject_attempts (institution_id);

CREATE TABLE student_backlog_events (
	subject_id UUID NOT NULL, 
	attempt_id UUID NOT NULL, 
	event_type VARCHAR(30) NOT NULL, 
	event_date DATE NOT NULL, 
	student_id UUID NOT NULL, 
	record_version INTEGER NOT NULL, 
	archived_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (attempt_id, event_type), 
	FOREIGN KEY(subject_id) REFERENCES student_subjects (id), 
	FOREIGN KEY(attempt_id) REFERENCES student_subject_attempts (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_backlog_events_institution_id ON student_backlog_events (institution_id);

CREATE INDEX ix_student_backlog_events_student_id ON student_backlog_events (student_id);

ALTER TABLE academic_batches ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE companies ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE courses ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE departments ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE role_permissions ADD FOREIGN KEY(role_id) REFERENCES roles (id);

ALTER TABLE role_permissions ADD FOREIGN KEY(permission_id) REFERENCES permissions (id);

ALTER TABLE users ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE audit_logs ADD FOREIGN KEY(actor_id) REFERENCES users (id);

ALTER TABLE audit_logs ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE company_hr_contacts ADD FOREIGN KEY(company_id) REFERENCES companies (id);

ALTER TABLE company_hr_contacts ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE company_locations ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE company_locations ADD FOREIGN KEY(company_id) REFERENCES companies (id);

ALTER TABLE company_notes ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE company_notes ADD FOREIGN KEY(company_id) REFERENCES companies (id);

ALTER TABLE company_relationship_history ADD FOREIGN KEY(company_id) REFERENCES companies (id);

ALTER TABLE company_relationship_history ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE filter_presets ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE filter_presets ADD FOREIGN KEY(user_id) REFERENCES users (id);

ALTER TABLE password_resets ADD FOREIGN KEY(user_id) REFERENCES users (id);

ALTER TABLE refresh_sessions ADD FOREIGN KEY(user_id) REFERENCES users (id);

ALTER TABLE user_role_assignments ADD FOREIGN KEY(role_id) REFERENCES roles (id);

ALTER TABLE user_role_assignments ADD FOREIGN KEY(user_id) REFERENCES users (id);

ALTER TABLE students ADD FOREIGN KEY(course_id) REFERENCES courses (id);

ALTER TABLE students ADD FOREIGN KEY(user_id) REFERENCES users (id);

ALTER TABLE students ADD FOREIGN KEY(department_id) REFERENCES departments (id);

ALTER TABLE students ADD FOREIGN KEY(specialization_id) REFERENCES specializations (id);

ALTER TABLE students ADD FOREIGN KEY(campus_id) REFERENCES campuses (id);

ALTER TABLE students ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE students ADD FOREIGN KEY(verified_by) REFERENCES users (id);

ALTER TABLE students ADD FOREIGN KEY(batch_id) REFERENCES academic_batches (id);

ALTER TABLE students ADD FOREIGN KEY(updated_by) REFERENCES users (id);

ALTER TABLE students ADD FOREIGN KEY(created_by) REFERENCES users (id);

ALTER TABLE students ADD CONSTRAINT uq_students_admission UNIQUE (institution_id, admission_number);

ALTER TABLE students ADD CONSTRAINT uq_students_code UNIQUE (institution_id, student_code);

ALTER TABLE placement_events ADD FOREIGN KEY(student_id) REFERENCES students (id);

ALTER TABLE placement_events ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE placement_events ADD FOREIGN KEY(company_id) REFERENCES companies (id);

ALTER TABLE student_addresses ADD FOREIGN KEY(student_id) REFERENCES students (id);

ALTER TABLE student_addresses ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE student_addresses ADD FOREIGN KEY(verified_by) REFERENCES users (id);

ALTER TABLE student_backlogs ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE student_backlogs ADD FOREIGN KEY(student_id) REFERENCES students (id);

ALTER TABLE student_contacts ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE student_contacts ADD FOREIGN KEY(student_id) REFERENCES students (id);

ALTER TABLE student_contacts ADD FOREIGN KEY(verified_by) REFERENCES users (id);

ALTER TABLE student_documents ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE student_documents ADD FOREIGN KEY(document_type_id) REFERENCES document_types (id);

ALTER TABLE student_documents ADD FOREIGN KEY(uploaded_by) REFERENCES users (id);

ALTER TABLE student_documents ADD FOREIGN KEY(student_id) REFERENCES students (id);

ALTER TABLE student_guardians ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE student_guardians ADD FOREIGN KEY(verified_by) REFERENCES users (id);

ALTER TABLE student_guardians ADD FOREIGN KEY(student_id) REFERENCES students (id);

ALTER TABLE student_internships ADD FOREIGN KEY(verified_by) REFERENCES users (id);

ALTER TABLE student_internships ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE student_internships ADD FOREIGN KEY(student_id) REFERENCES students (id);

ALTER TABLE student_projects ADD FOREIGN KEY(student_id) REFERENCES students (id);

ALTER TABLE student_projects ADD FOREIGN KEY(verified_by) REFERENCES users (id);

ALTER TABLE student_projects ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE student_qualifications ADD FOREIGN KEY(verified_by) REFERENCES users (id);

ALTER TABLE student_qualifications ADD FOREIGN KEY(student_id) REFERENCES students (id);

ALTER TABLE student_qualifications ADD FOREIGN KEY(grading_scheme_id) REFERENCES grading_schemes (id);

ALTER TABLE student_qualifications ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE student_qualifications ADD CONSTRAINT ck_qualification_percentage CHECK (percentage IS NULL OR percentage BETWEEN 0 AND 100);

ALTER TABLE student_qualifications ADD CONSTRAINT ck_qualification_marks CHECK (marks_obtained IS NULL OR (marks_obtained >= 0 AND maximum_marks >= marks_obtained));

ALTER TABLE student_skills ADD FOREIGN KEY(student_id) REFERENCES students (id);

ALTER TABLE student_skills ADD FOREIGN KEY(skill_catalog_id) REFERENCES skill_catalog (id);

ALTER TABLE student_skills ADD FOREIGN KEY(verified_by) REFERENCES users (id);

ALTER TABLE student_skills ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE student_certifications ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE student_certifications ADD FOREIGN KEY(evidence_document_id) REFERENCES student_documents (id);

ALTER TABLE student_certifications ADD FOREIGN KEY(verified_by) REFERENCES users (id);

ALTER TABLE student_certifications ADD FOREIGN KEY(student_id) REFERENCES students (id);

ALTER TABLE student_semesters ADD FOREIGN KEY(student_id) REFERENCES students (id);

ALTER TABLE student_semesters ADD FOREIGN KEY(grading_scheme_id) REFERENCES grading_schemes (id);

ALTER TABLE student_semesters ADD FOREIGN KEY(institution_id) REFERENCES institutions (id);

ALTER TABLE student_semesters ADD FOREIGN KEY(degree_enrollment_id) REFERENCES student_degree_enrollments (id);

ALTER TABLE student_semesters ADD CONSTRAINT ck_semester_sgpa_scale CHECK (sgpa IS NULL OR sgpa BETWEEN 0 AND 100);

ALTER TABLE student_semesters ADD CONSTRAINT ck_semester_cgpa_scale CHECK (cgpa IS NULL OR cgpa BETWEEN 0 AND 100);
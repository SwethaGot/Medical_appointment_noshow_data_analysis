-- Data cleaning
select * from medical_appointments
limit 10;

Alter table medical_appointments
	change column Hipertension hypertension int,
    change column Handcap disability_count int,
    change column `No-show` no_show varchar(3);
    
select ScheduledDay, AppointmentDay from medical_appointments
limit 10;

alter table medical_appointments
	add column ScheduledDay_clean datetime,
    add column AppointmentDay_clean date;
    
update medical_appointments
	set ScheduledDay_clean = str_to_date(replace(replace(scheduledDay, 'T', ' '), 'Z', ''), '%Y-%m-%d %H:%i:%s'),
		AppointmentDay_clean = str_to_date(replace(replace(AppointmentDay, 'T', ' '), 'Z', ''), '%Y-%m-%d %H:%i:%s');
        
select ScheduledDay_clean, AppointmentDay_clean from medical_appointments
limit 10;

alter table medical_appointments
	drop column ScheduledDay,
    drop column AppointmentDay;
    
alter table medical_appointments
	change column ScheduledDay_clean ScheduledDay datetime,
    change column AppointmentDay_clean AppointmentDay date;
    
select
	min(Age),
    max(Age)
from medical_appointments;

delete from medical_appointments
where Age = -1;

alter table medical_appointments add column lead_time_days int;

update medical_appointments
set lead_time_days = datediff(AppointmentDay, date(ScheduledDay));

select 
	min(lead_time_days),
    max(lead_time_days)
from medical_appointments;

select * from medical_appointments
where lead_time_days < 0;

delete from medical_appointments
where lead_time_days < 0;

-- Data exploration
-- Whats the overall no show rate?
select no_show,
	count(*) as total_appointments,
	round(count(*) * 100.0 / (select count(*) from medical_appointments ), 2) as
    pct_of_total
from medical_appointments
group by no_show;

-- What factors push the no show rate?
-- 1. Does day of the week matter?
select
	dayname(AppointmentDay) as appointment_day,
    count(*) as total_no_appointments,
    sum(case when no_show = 'Yes' then 1 else 0 end) as no_shows,
    round(sum(case when no_show = 'Yes' then 1 else 0 end) * 100 / count(*), 2) as pct_of_no_shows
from medical_appointments
group by dayname(AppointmentDay)
order by pct_of_no_shows desc;

-- 2. Does lead time matter?
select
	case
		when lead_time_days = 0 then 'same day'
        when lead_time_days between 1 and 3 then 'short (1-3 days)'
        when lead_time_days between 4 and 7 then 'within a week'
        else 'long lead (8+ days)'
	end as lead_time_bucket,
    count(*) as total_no_of_appointments,
    round(sum(case when no_show = 'Yes' then 1 else 0 end) * 100 / count(*), 2) as no_show_rate
from medical_appointments
group by lead_time_bucket
order by no_show_rate desc;

-- 3. Does age matter?
select
	case
		when age between 0 and 12 then 'Child'
        when age between 13 and 19 then 'Teen'
        when age between 20 and 39 then 'Young Adult'
        when age between 40 and 59 then 'Adult'
        else 'senior'
	end as age_group,
    count(*) as total_no_appointments,
    round(sum(case when no_show = 'Yes' then 1 else 0 end) * 100 / count(*), 2) as no_show_rate
from medical_appointments
group by age_group
order by no_show_rate desc;

-- 4. Does sms remainders help?
select
	case when sms_received = 1 then 'received sms' else 'no sms' end as sms_status,
    count(*) as total_no_appointments,
    round(sum(case when no_show = 'Yes' then 1 else 0 end) * 100 / count(*), 2) as no_show_rate
from medical_appointments
group by sms_status;

 -- 5. Neighborhood
SELECT
    Neighbourhood,
		COUNT(*) AS total_no_of_appointments,
		ROUND(SUM(CASE WHEN no_show = 'Yes' THEN 1 ELSE 0 END) * 100 / COUNT(*), 2) AS no_show_rate,
		RANK() OVER (
        ORDER BY ROUND(SUM(CASE WHEN no_show = 'Yes' THEN 1 ELSE 0 END) * 100 / COUNT(*), 2) DESC) AS risk_rank
    from medical_appointments
    group by Neighbourhood
    having count(*) >= 100
    order by no_show_rate desc
    limit 15;

-- 6. Patient history
select
	PatientId,
    AppointmentID,
    AppointmentDay,
    no_show,
    count(*) over(
    partition by PatientID
    order by AppointmentDay
    rows between unbounded preceding and 1 preceding) as prior_appointments,
    sum(case when no_show = 'Yes' then 1 else 0 end) over
    (partition by PatientID
    order by AppointmentDay
    rows between unbounded preceding and 1 preceding) as prior_no_shows
from medical_appointments
order by PatientID, AppointmentDay;

--

CREATE VIEW v_appointment_risk AS
WITH patient_history AS (
    SELECT
        PatientId,
        AppointmentID,
        AppointmentDay,
        Neighbourhood,
        lead_time_days,
        sms_received,
        Scholarship,
        no_show,
        COUNT(*) OVER (
            PARTITION BY PatientId 
            ORDER BY AppointmentDay 
            ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
        ) AS prior_appointments,
        SUM(CASE WHEN no_show = 'Yes' THEN 1 ELSE 0 END) OVER (
            PARTITION BY PatientId 
            ORDER BY AppointmentDay 
            ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
        ) AS prior_no_shows
    FROM medical_appointments
)
SELECT
    PatientId,
    AppointmentID,
    AppointmentDay,
    Neighbourhood,
    lead_time_days,
    prior_appointments,
    prior_no_shows,
    ROUND(prior_no_shows / NULLIF(prior_appointments, 0), 2) AS prior_no_show_rate,
    CASE
        WHEN prior_appointments = 0 THEN 'New Patient - Monitor'
        WHEN (prior_no_shows / NULLIF(prior_appointments, 0)) >= 0.5 
             OR lead_time_days >= 8 THEN 'High Risk'
        WHEN (prior_no_shows / NULLIF(prior_appointments, 0)) >= 0.2 
             OR lead_time_days BETWEEN 4 AND 7 THEN 'Medium Risk'
        ELSE 'Low Risk'
    END AS risk_tier
FROM patient_history;

SELECT
* 
FROM v_appointment_risk
WHERE risk_tier = 'High Risk'
ORDER BY AppointmentDay
Limit 50;




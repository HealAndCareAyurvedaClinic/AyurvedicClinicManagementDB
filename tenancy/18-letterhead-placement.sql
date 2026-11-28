/*
    Where the logo and the clinic's details sit on the letterhead.

    ---------------------------------------------------------------- the problem

    17-clinic-settings.sql let a clinic choose one of four prescription templates, and
    the template decided the arrangement: Classic put the logo left and the text right,
    Centered stacked both down the middle. A clinic that wanted its logo on the right,
    or its address left-aligned under a centred mark, had no way to say so -- the only
    choice was between two fixed arrangements somebody else picked.

    It also made the Settings screen's preview a lie in a small way: the preview could
    show the chosen template, but there was nothing to adjust, so there was nothing to
    preview.

    ---------------------------------------------------------------- what this adds

      logo_position       Left | Center | Right   -- where the mark sits
      header_text_align   Left | Center | Right   -- how the clinic block is aligned

    The four templates stay, and keep their jobs: Compact is a density, Preprinted is
    the one that suppresses the header when printing, and all four now act as PRESETS
    for the two columns here rather than hard-coding the arrangement. Choosing Centered
    on the Settings screen writes Center/Center into these; the clinic can then move
    either one without losing the rest of the template.

    So at render time there is one source of truth for the arrangement -- these two
    columns -- and the template is consulted only for density and for whether a header
    is drawn at all. That is deliberately not two systems describing the same thing.

    ---------------------------------------------------------------- backfill

    Existing rows are given the arrangement their current template already produced, so
    nobody's letterhead moves because this ran:

      Centered  -> Center / Center
      anything  -> Left / Right     (what Classic and Compact drew)

    Idempotent. Safe to re-run: the columns are added only if absent, and the backfill
    only touches rows that have not been given a value.
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
GO

---------------------------------------------------------------- guard
IF OBJECT_ID('dbo.clinic_settings', 'U') IS NULL
BEGIN
    -- Refuse rather than corrupt: this migration edits a table 17 creates, and running
    -- it against a database that never had 17 would otherwise fail halfway with a less
    -- obvious message.
    THROW 51018, 'dbo.clinic_settings does not exist. Apply 17-clinic-settings.sql first.', 1;
END
GO

---------------------------------------------------------------- 1. the columns
IF COL_LENGTH('dbo.clinic_settings', 'logo_position') IS NULL
BEGIN
    ALTER TABLE dbo.clinic_settings ADD logo_position NVARCHAR(10) NULL;
    PRINT '  clinic_settings.logo_position added';
END
ELSE
    PRINT '  clinic_settings.logo_position already present';
GO

IF COL_LENGTH('dbo.clinic_settings', 'header_text_align') IS NULL
BEGIN
    ALTER TABLE dbo.clinic_settings ADD header_text_align NVARCHAR(10) NULL;
    PRINT '  clinic_settings.header_text_align added';
END
ELSE
    PRINT '  clinic_settings.header_text_align already present';
GO

---------------------------------------------------------------- 2. backfill
-- Separate batch: the columns have to exist before they can be written to.
UPDATE dbo.clinic_settings
   SET logo_position = CASE WHEN prescription_template = N'Centered' THEN N'Center' ELSE N'Left' END
 WHERE logo_position IS NULL;
PRINT '  logo_position backfilled: ' + CAST(@@ROWCOUNT AS VARCHAR);

UPDATE dbo.clinic_settings
   SET header_text_align = CASE WHEN prescription_template = N'Centered' THEN N'Center' ELSE N'Right' END
 WHERE header_text_align IS NULL;
PRINT '  header_text_align backfilled: ' + CAST(@@ROWCOUNT AS VARCHAR);
GO

---------------------------------------------------------------- 3. make them required
-- Defaults first, so a row inserted by an older build still lands somewhere sensible,
-- then NOT NULL once every existing row has a value.
IF NOT EXISTS (SELECT 1 FROM sys.objects WHERE name = 'DF_clinic_settings_logo_position' AND type = 'D')
BEGIN
    ALTER TABLE dbo.clinic_settings ADD CONSTRAINT DF_clinic_settings_logo_position
        DEFAULT (N'Left') FOR logo_position;
END

IF NOT EXISTS (SELECT 1 FROM sys.objects WHERE name = 'DF_clinic_settings_text_align' AND type = 'D')
BEGIN
    ALTER TABLE dbo.clinic_settings ADD CONSTRAINT DF_clinic_settings_text_align
        DEFAULT (N'Right') FOR header_text_align;
END
GO

IF EXISTS (SELECT 1 FROM sys.columns
            WHERE object_id = OBJECT_ID('dbo.clinic_settings')
              AND name = 'logo_position' AND is_nullable = 1)
BEGIN
    ALTER TABLE dbo.clinic_settings ALTER COLUMN logo_position NVARCHAR(10) NOT NULL;
    PRINT '  logo_position is now NOT NULL';
END

IF EXISTS (SELECT 1 FROM sys.columns
            WHERE object_id = OBJECT_ID('dbo.clinic_settings')
              AND name = 'header_text_align' AND is_nullable = 1)
BEGIN
    ALTER TABLE dbo.clinic_settings ALTER COLUMN header_text_align NVARCHAR(10) NOT NULL;
    PRINT '  header_text_align is now NOT NULL';
END
GO

---------------------------------------------------------------- 4. vocabularies
-- Added after the backfill, so the constraint is checked against rows that already
-- satisfy it rather than failing the migration on its own data.
IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = 'CK_clinic_settings_logo_position')
BEGIN
    ALTER TABLE dbo.clinic_settings WITH CHECK
        ADD CONSTRAINT CK_clinic_settings_logo_position
        CHECK (logo_position IN (N'Left', N'Center', N'Right'));
    PRINT '  CK_clinic_settings_logo_position added';
END

IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = 'CK_clinic_settings_text_align')
BEGIN
    ALTER TABLE dbo.clinic_settings WITH CHECK
        ADD CONSTRAINT CK_clinic_settings_text_align
        CHECK (header_text_align IN (N'Left', N'Center', N'Right'));
    PRINT '  CK_clinic_settings_text_align added';
END
GO

---------------------------------------------------------------- report
SELECT 'arrangements: ' + logo_position + ' logo / ' + header_text_align + ' text  ('
     + CAST(COUNT(*) AS VARCHAR) + ' clinic' + CASE WHEN COUNT(*) = 1 THEN '' ELSE 's' END + ')'
  FROM dbo.clinic_settings
 GROUP BY logo_position, header_text_align;

/* =====================================================================
   10_backup_restore_demo.sql  -  system recovery with backup and restore
   Optional demo. Run in SSMS as an administrator.
   STOP THE WEBSITE API FIRST (Ctrl+C in its terminal): the restore needs
   every other connection to the database closed. Start it again after.

   Story:
     1. Take a full backup.
     2. A "disaster": the whole audit history is deleted by mistake.
     3. Restore the backup: the audit history is back.

   The backup file is written to SQL Server's default backup folder.
   ===================================================================== */
USE ExpenseBudgetDB;
GO
SET NOCOUNT ON;

/* ---- 1. full backup ---- */
PRINT '===== 1. full backup =====';
SELECT COUNT(*) AS AuditRowsBeforeBackup FROM dbo.AuditLog;

BACKUP DATABASE ExpenseBudgetDB
    TO DISK = N'ExpenseBudgetDB_demo.bak'
    WITH INIT, NAME = N'ExpenseBudgetDB full backup (recovery demo)';
GO

/* ---- 2. the disaster ---- */
PRINT '';
PRINT '===== 2. disaster: audit history deleted =====';
DELETE FROM dbo.AuditLog;
SELECT COUNT(*) AS AuditRowsAfterDisaster FROM dbo.AuditLog;
GO

/* ---- 3. restore ---- */
PRINT '';
PRINT '===== 3. restore from the backup =====';
USE master;
GO

-- close all other connections, then replace the damaged database with the backup
ALTER DATABASE ExpenseBudgetDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;

RESTORE DATABASE ExpenseBudgetDB
    FROM DISK = N'ExpenseBudgetDB_demo.bak'
    WITH REPLACE, RECOVERY;

ALTER DATABASE ExpenseBudgetDB SET MULTI_USER;
GO

USE ExpenseBudgetDB;
GO
SELECT COUNT(*) AS AuditRowsAfterRestore FROM dbo.AuditLog;

-- History of backups taken on this server for this database
SELECT TOP (5) backup_start_date, backup_finish_date,
       CASE type WHEN 'D' THEN 'Full' WHEN 'I' THEN 'Differential' WHEN 'L' THEN 'Log' END AS BackupType,
       CAST(backup_size / 1048576.0 AS DECIMAL(10,2)) AS SizeMB
FROM msdb.dbo.backupset
WHERE database_name = 'ExpenseBudgetDB'
ORDER BY backup_finish_date DESC;

PRINT '';
PRINT 'Backup and restore demo finished. Start the website API again.';
GO

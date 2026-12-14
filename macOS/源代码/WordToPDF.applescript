-- Work only with the uniquely named temporary copy. Never target the active document.
on run argv
    set inputFile to POSIX file (item 1 of argv) as alias
    set copyName to item 2 of argv
    set outputPath to item 3 of argv
    with timeout of 120 seconds
        tell application id "com.microsoft.Word"
            set previousSecurity to automation security
            try
                set automation security to msoAutomationSecurityForceDisable
                open inputFile confirm conversions false add to recent files false
                set automation security to previousSecurity
                set tempDoc to get document copyName
                save as tempDoc file name outputPath file format format PDF
                close document copyName saving no
            on error msg number codeNumber
                try
                    set automation security to previousSecurity
                end try
                try
                    close document copyName saving no
                end try
                error msg number codeNumber
            end try
        end tell
    end timeout
end run

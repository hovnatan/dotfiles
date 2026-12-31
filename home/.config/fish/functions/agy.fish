# agy has no settings.json key for Remote Control at startup.
function agy --wraps agy --description 'agy with Remote Control on'
    command agy --remote-control $argv
end

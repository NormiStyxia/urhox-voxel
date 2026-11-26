-- 临时诊断：确认 Quaternion 组合与 SetCollisionBox 的 localRotation 是否真的生效。
function Start()
    local yaw, pitch = 0, math.atan(5.625 / 7.5)
    local qa = Quaternion(yaw, Vector3(0, 1, 0))
    local qb = Quaternion(-pitch, Vector3(1, 0, 0))
    print("DIAG qa=" .. tostring(qa))
    print("DIAG qb=" .. tostring(qb))
    local ok, combo = pcall(function() return qa * qb end)
    print("DIAG combo ok=" .. tostring(ok) .. " value=" .. tostring(combo))
    if ok and combo then
        local n = combo * Vector3(0, 1, 0)
        local z = combo * Vector3(0, 0, 1)
        print(string.format("DIAG combo*UP=(%.3f,%.3f,%.3f) combo*Z=(%.3f,%.3f,%.3f)", n.x, n.y, n.z, z.x, z.y, z.z))
    end
    engine:Exit()
end

-- 回归：真实入口分帧启动必须完成，不能仅以没有错误日志为成功。
local V = _G['V']
V.atFrame(8000, function()
    local game = rawget(_G, 'RUINS')
    V.assert(game ~= nil, '分帧启动必须完成并发布 RUINS')
    if game then
        V.assert(game.scene ~= nil and game.scene.updateEnabled, '场景恢复更新')
        V.assert(game.startup.job == nil, '启动协程已清理')
        V.assert(not game.startup.loading.IsActive(), '加载界面已退出')
        V.assert(game.nomiCtl ~= nil, '角色控制器已就绪')
    end
end)

-- tcn_tsd_give 1.13b
-- author jb321
-- date 12/07/21
-- updated 2/9/24
-- Assumes you have already determined you have the item in TSD
local mq = require('mq')

local lib = require('tcn_library')
local movement = require('tcn_movement')

local function return_number(str, int)
    local counter = 0
    for number in string.gmatch(str, '([^,]+)') do
        counter = counter + 1
        if counter == int then return tonumber(number) end
    end
    return
end

-- was 1000 changed speed
mq.delay(1)

local args = ...
args = string.gsub(args, '"', '')
-- print(args)
local item_id = return_number(args, 1)

-- local item_name = mq.TLO.TradeskillDepot.FindItem(item_id)()

-- get name
local item_qty = return_number(args, 2)
local pc_id = return_number(args, 3)

movement.bank()

-- Open bank window
if not mq.TLO.Window('BigBankWnd').Open() then
    mq.cmd('/nomodkey /click right target')
    mq.delay(1000)
end

lib.GrabTSDItemID(item_id, item_qty)

lib.ClearCursor()

mq.delay(1000)

-- Close Depot Window
if mq.TLO.Window('TradeskillDepotWnd').Open() then
    mq.TLO.Window('TradeskillDepotWnd').DoClose()
    mq.delay(1000)
end

-- Close Bank window
if mq.TLO.Window('BigBankWnd').Open() then
    mq.delay(1000)
    mq.TLO.Window('BigBankWnd').DoClose()
    -- mq.cmd('/notify BigBankWnd BIGB_DoneButton leftmouseup')
    mq.delay(1000)
end

-- Close Find Item Window
if mq.TLO.Window('FindItemWnd').Open() then
    -- Reset
    mq.cmd('/notify FindItemWnd FIW_Default leftmouseup')
    mq.delay(1000)
    mq.TLO.Window('FindItemWnd').DoClose()
    mq.delay(1000)
end

-- Close Inventory
if mq.TLO.Window('InventoryWindow').Open() then
    mq.TLO.Window('InventoryWindow').DoClose()
    mq.delay(1000)
end

mq.delay(1000)

-- changed speed
-- mq.delay(1000)
------mq.delay(1000)
----mq.cmd('/cleanup')
----mq.delay(1000)

-- mq.delay(1500)

-- Run to requester
mq.cmd('/squelch /nav spawn id ' .. pc_id .. ' | dist=20')
while mq.TLO.Nav.Active() do mq.delay(1) end
mq.delay(500)
-- Target the requester
mq.cmd('/target =' .. mq.TLO.Spawn(pc_id)())
mq.delay(500)
-- Pick up requested item and quantity
lib.GrabItemID(item_id, item_qty)

mq.delay(1000)

-- Open Give Window
if not mq.TLO.Window('GiveWnd').Open() then
    mq.cmd('/doevents')
    mq.cmd('/click left target')
    mq.delay(1000)
end
mq.delay(1500)
-- Click Trade
mq.cmd('/notify TradeWnd TRDW_Trade_Button leftmouseup')
mq.delay(500)
return

--!strict

-- Re-export shared WarehouseVisualBuilder so both Server plots and Client ViewportFrame previews
-- render the EXACT 1:1 in-game Warehouse architecture.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
return require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("utils"):WaitForChild("WarehouseVisualBuilder")
)

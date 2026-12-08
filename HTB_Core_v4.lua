-- HTB CORE / 04 | Script direto para o painel do Hack The Battle.
-- Cliente Luau. Nao usa script.Parent, loadstring, CoreGui ou gethui.
-- Interface Drawing (se disponivel) ou PlayerGui. Firewall removido.
-- As habilidades sao locais e dependem das permissoes do motor HTB.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer
assert(LocalPlayer, "HTB: este script precisa rodar no cliente")

local function warnHTB(msg) warn("[HTB Core] " .. tostring(msg)) end
for _,key in ipairs({"HTB_Core_v4","HTB_Core_v3"}) do
    local old = _G[key]
    if type(old) == "table" and type(old.stop) == "function" then pcall(old.stop) end
end
local state = {alive=true, connections={}, objects={}, highlights={}}
_G.HTB_Core_v4 = state
local C = {
    bg=Color3.fromRGB(15,16,20), card=Color3.fromRGB(24,25,31),
    line=Color3.fromRGB(49,50,59), red=Color3.fromRGB(207,66,82),
    soft=Color3.fromRGB(70,31,41), text=Color3.fromRGB(240,240,245),
    muted=Color3.fromRGB(153,156,168), green=Color3.fromRGB(95,206,152),
    blue=Color3.fromRGB(105,166,242)
}
local function connect(signal,fn)
    local c=signal:Connect(fn); table.insert(state.connections,c); return c
end
local function optionalConnect(obj,name,fn)
    local ok,err=pcall(function() connect(obj[name],fn) end)
    if not ok then warnHTB(name..": "..tostring(err)) end
    return ok
end
local function clamp(v,a,b) return math.max(a,math.min(v,b)) end
local function rgb(r,g,b) return Color3.fromRGB(r,g,b) end
local cfg={precision=false,fov=100,smooth=45,team=true,visible=true,circle=true,hold=true,
    phantom=false,outline=true,names=true,health=true,distance=true,walls=true,range=220,
    velocity=false,speed=24,jump=false,power=60,compact=false}
local defaults={}; for k,v in pairs(cfg) do defaults[k]=v end
local opened=true; local tab=1; local page=1; local held=false; local holdInput=nil
local hitboxes={}; local activeSlider=nil
local inputLayer; local inputButtons={}; local inputMode="TOUCH / MOUSE"
local inputCount=0; local inputReceived=0; local dirty=true; local refreshInput
local currentError=nil; local backend; local gui; local baseMovement
local pools={ui={}, overlay={}}; local used={ui=0,overlay=0}

-- API Drawing: testamos os tipos necessarios, nao presumimos que todos existem.
local function drawingRemove(o) pcall(function() o:Remove() end) end
local function drawingAvailable()
    if not Drawing or type(Drawing.new)~="function" then return false end
    local test={}
    local ok=pcall(function()
        for _,kind in ipairs({"Square","Text","Circle"}) do
            local o=Drawing.new(kind); table.insert(test,o); o.Visible=false
        end
    end)
    for _,o in ipairs(test) do drawingRemove(o) end
    return ok
end
local function usePlayerGui()
    local ok,err=pcall(function()
        local pg=LocalPlayer:FindFirstChildOfClass("PlayerGui")
        assert(pg,"PlayerGui indisponivel")
        gui=Instance.new("ScreenGui"); gui.Name="HTB_Core_v4"; gui.ResetOnSpawn=false
        gui.IgnoreGuiInset=true; gui.DisplayOrder=100; gui.ZIndexBehavior=Enum.ZIndexBehavior.Global
        pcall(function() gui.ScreenInsets=Enum.ScreenInsets.None end)
        gui.Parent=pg
    end)
    if not ok then warnHTB(err); return false end
    backend="PlayerGui"; return true
end
if drawingAvailable() then backend="Drawing"
elseif not usePlayerGui() then error("HTB: Drawing Square/Text/Circle e PlayerGui indisponiveis",0) end
local function create(kind)
    local obj,stroke,round
    if backend=="Drawing" then
        obj=Drawing.new(kind); obj.Visible=false
    else
        obj=Instance.new(kind=="Text" and "TextLabel" or "Frame")
        obj.Visible=false; obj.BorderSizePixel=0; obj.BackgroundTransparency=1
        if kind=="Text" then
            obj.Font=Enum.Font.GothamMedium; obj.TextXAlignment=Enum.TextXAlignment.Left
            obj.TextYAlignment=Enum.TextYAlignment.Center; obj.TextTruncate=Enum.TextTruncate.AtEnd
        else
            stroke=Instance.new("UIStroke"); stroke.ApplyStrokeMode=Enum.ApplyStrokeMode.Border; stroke.Enabled=false; stroke.Parent=obj
            round=Instance.new("UICorner"); round.Parent=obj
        end
        obj.Parent=gui
    end
    local item={kind=kind,obj=obj,stroke=stroke,round=round}
    state.objects[item]=true; return item
end
local function acquire(layer,kind)
    used[layer]=used[layer]+1; local n=used[layer]; local pool=pools[layer]; local a=pool[n]
    if a and a.kind~=kind then
        if backend=="Drawing" then drawingRemove(a.obj) else a.obj:Destroy() end
        state.objects[a]=nil; a=nil
    end
    if not a then a=create(kind); pool[n]=a end
    return a
end
local function hideUnused(layer)
    for n=used[layer]+1,#pools[layer] do pools[layer][n].obj.Visible=false end
end
local function rect(layer,x,y,w,h,color,z,filled,alpha,radius)
    if w<=0 or h<=0 then return end
    local a=acquire(layer,"Square"); local o=a.obj; filled=filled~=false; alpha=alpha or 1
    if backend=="Drawing" then
        o.Position=Vector2.new(x,y); o.Size=Vector2.new(w,h); o.Color=color
        o.Filled=filled; o.Thickness=1; o.Transparency=alpha; pcall(function() o.ZIndex=z end)
    else
        o.Position=UDim2.fromOffset(x,y); o.Size=UDim2.fromOffset(w,h); o.ZIndex=z
        o.BackgroundColor3=color; o.BackgroundTransparency=filled and 1-alpha or 1
        a.stroke.Enabled=not filled; a.stroke.Color=color; a.stroke.Transparency=1-alpha
        a.round.CornerRadius=UDim.new(0,radius or 0)
    end
    o.Visible=true
end
local function textAt(layer,s,x,y,w,h,size,color,z,center)
    local a=acquire(layer,"Text"); local o=a.obj
    if backend=="Drawing" then
        o.Text=tostring(s); o.Size=size; o.Color=color; o.Center=center==true; o.Outline=layer=="overlay"
        o.Position=Vector2.new(center and x+w/2 or x,y+(h-size)/2); o.Transparency=1; pcall(function() o.ZIndex=z end)
    else
        o.Text=tostring(s); o.TextSize=size; o.TextColor3=color; o.ZIndex=z
        o.Position=UDim2.fromOffset(x,y); o.Size=UDim2.fromOffset(w,h)
        o.TextXAlignment=center and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left
        o.TextStrokeTransparency=layer=="overlay" and .35 or 1
    end
    o.Visible=true
end
local function circle(layer,x,y,r,color,z,alpha)
    local a=acquire(layer,"Circle"); local o=a.obj
    if backend=="Drawing" then
        o.Position=Vector2.new(x,y); o.Radius=r; o.Color=color; o.Filled=false
        o.Thickness=1; o.NumSides=64; o.Transparency=alpha or .75; pcall(function() o.ZIndex=z end)
    else
        o.Position=UDim2.fromOffset(x-r,y-r); o.Size=UDim2.fromOffset(r*2,r*2); o.ZIndex=z
        o.BackgroundTransparency=1; a.round.CornerRadius=UDim.new(1,0)
        a.stroke.Enabled=true; a.stroke.Color=color; a.stroke.Transparency=1-(alpha or .75)
    end
    o.Visible=true
end
local function box(x,y,w,h,color,z,filled,alpha,radius) rect("ui",x,y,w,h,color,z,filled,alpha,radius) end
local function txt(s,x,y,w,h,size,color,z,center) textAt("ui",s,x,y,w,h,size,color,z,center) end
local function hit(x,y,w,h,fn,kind) table.insert(hitboxes,{x=x,y=y,w=w,h=h,fn=fn,kind=kind}) end
local function inside(b,p) return p.X>=b.x and p.X<=b.x+b.w and p.Y>=b.y and p.Y<=b.y+b.h end
local function button(s,x,y,w,h,fn,selected)
    box(x,y,w,h,selected and C.soft or C.card,23,true,1,7)
    txt(s,x,y,w,h,12,selected and C.red or C.text,24,true); hit(x,y,w,h,fn)
end
local function resetMovement()
    local m=baseMovement; baseMovement=nil
    if not m then return end
    pcall(function()
        if m.h.Parent then
            if m.appliedSpeed and m.h.WalkSpeed==m.appliedSpeed then m.h.WalkSpeed=m.speed end
            if m.appliedPower and m.h.JumpPower==m.appliedPower then m.h.JumpPower=m.power end
            if m.appliedHeight and m.h.JumpHeight==m.appliedHeight then m.h.JumpHeight=m.height end
        end
    end)
end
local function reset()
    resetMovement(); for k,v in pairs(defaults) do cfg[k]=v end; held=false; currentError=nil
end
local rows={
    {{"toggle","Ativar Precision","precision"},{"slider","Raio FOV","fov",30,250," px"},
     {"slider","Suavizacao","smooth",0,100,"%"},{"toggle","Ignorar aliados","team"},
     {"toggle","Somente visiveis","visible"},{"toggle","Circulo de mira","circle"},{"toggle","Segurar MIRA","hold"}},
    {{"toggle","Ativar Phantom","phantom"},{"toggle","Contorno / caixa","outline"},{"toggle","Nome","names"},
     {"toggle","Barra de vida","health"},{"toggle","Distancia","distance"},{"toggle","Atraves de paredes","walls"},
     {"slider","Alcance visual","range",30,500," st"}},
    {{"toggle","Ativar Velocity","velocity"},{"slider","Velocidade","speed",16,50,""},
     {"toggle","Salto aprimorado","jump"},{"slider","Forca do salto","power",50,100,""}},
    {{"toggle","Modo compacto","compact"},{"button","Restaurar padrao",reset},{"button","Encerrar painel",function() state.stop() end}}
}
local names={"Precision","Phantom","Velocity","Config"}
local descriptions={"Controle de mira","Leitura visual da arena","Movimentacao e salto","Preferencias do painel"}
local function viewport()
    local camera=workspace.CurrentCamera
    return camera and camera.ViewportSize or Vector2.new(800,360)
end
local function drawUI()
    used.ui=0; hitboxes={}; local view=viewport(); local W,H=view.X,view.Y
    if not opened then
        button("HTB",W-72,math.floor(H*.32),58,44,function() opened=true; held=false end,true)
        if cfg.precision and cfg.hold then
            local x,y=W-175,H-130
            box(x,y,66,48,held and C.red or C.soft,23,true,1,10)
            txt("MIRA",x,y,66,48,13,C.text,24,true)
            hit(x,y,66,48,function() held=true end,"hold")
        end
        hideUnused("ui"); return
    end
    local w=math.min(W-20,cfg.compact and 360 or 440)
    local h=math.min(H-16,cfg.compact and 312 or 410)
    if w<160 or h<160 then hideUnused("ui"); return end
    local x,y=math.floor((W-w)/2),math.floor((H-h)/2)
    box(x+3,y+4,w,h,rgb(0,0,0),20,true,.45,13)
    box(x,y,w,h,C.bg,21,true,1,13); box(x,y,w,h,C.line,22,false,1,13)
    box(x+12,y+10,34,32,C.soft,23,true,1,7); txt("H",x+12,y+10,34,32,20,C.red,24,true)
    txt("HTB / CORE",x+56,y+8,w-110,22,17,C.text,24)
    txt("OFFICIAL TEMPLATE / 04",x+56,y+29,w-110,13,10,C.muted,24)
    button("-",x+w-57,y+6,45,40,function() opened=false; held=false; activeSlider=nil end)
    box(x+12,y+49,w-24,1,C.red,23,true,.8)
    local tw=(w-24)/4
    for i,n in ipairs(names) do
        local ix=i; button(n,x+12+(i-1)*tw,y+56,tw-4,38,function() tab=ix; page=1; activeSlider=nil end,tab==i)
    end
    txt(descriptions[tab],x+14,y+96,w-28,22,12,C.muted,24)
    local start=y+124; local rowH=36; local footer=y+h-26
    local capacity=math.max(1,math.floor((footer-30-start)/rowH))
    local list=rows[tab]; local pageCount=math.max(1,math.ceil(#list/capacity)); page=clamp(page,1,pageCount)
    local first=(page-1)*capacity+1; local last=math.min(#list,first+capacity-1)
    for i=first,last do
        local row=list[i]; local ry=start+(i-first)*rowH; local rx=x+12; local rw=w-24
        box(rx,ry,rw,rowH-4,C.card,23,true,1,7)
        if row[1]=="toggle" then
            local key=row[3]; txt(row[2],rx+10,ry,rw-76,rowH-4,12,C.text,24)
            local sx=rx+rw-52; box(sx,ry+6,42,20,cfg[key] and C.red or C.line,24,true,1,10)
            box(sx+(cfg[key] and 23 or 3),ry+9,16,14,C.text,25,true,1,7)
            hit(rx,ry,rw,rowH-4,function() cfg[key]=not cfg[key]; if key=="hold" then held=false end; if key=="velocity" and not cfg[key] then resetMovement() end end)
        elseif row[1]=="slider" then
            local key,lo,hi=row[3],row[4],row[5]
            local labelW=math.floor(rw*.40); local sx=rx+labelW; local sw=math.max(20,rw-labelW-53)
            txt(row[2],rx+9,ry,labelW-9,rowH-4,12,C.text,24)
            box(sx,ry+14,sw,4,C.line,24,true,1,2)
            local f=clamp((cfg[key]-lo)/(hi-lo),0,1)
            box(sx,ry+14,math.max(1,sw*f),4,C.red,25,true,1,2)
            box(sx+sw*f-4,ry+10,9,12,C.text,26,true,1,4)
            txt(tostring(cfg[key])..row[6],rx+rw-48,ry,45,rowH-4,11,C.muted,24,true)
            local function set(p) cfg[key]=math.floor(lo+clamp((p.X-sx)/sw,0,1)*(hi-lo)+.5) end
            hit(sx-8,ry,sw+16,rowH-4,set,"slider")
        else
            txt(row[2],rx+10,ry,rw-20,rowH-4,12,C.text,24); hit(rx,ry,rw,rowH-4,row[3])
        end
    end
    if pageCount>1 then
        button("<",x+12,footer-28,36,24,function() page=math.max(1,page-1) end)
        txt(page.." / "..pageCount,x+52,footer-28,w-104,24,11,C.muted,24,true)
        button(">",x+w-48,footer-28,36,24,function() page=math.min(pageCount,page+1) end)
    end
    box(x+12,footer,w-24,1,C.line,23,true)
    local n=(cfg.precision and 1 or 0)+(cfg.phantom and 1 or 0)+(cfg.velocity and 1 or 0)
    txt(currentError or (inputMode.." / "..n.." / toque "..inputReceived.." / OK "..inputCount),x+14,footer+2,w-28,21,10,currentError and C.red or C.muted,24)
    hideUnused("ui")
end

-- A interface aparece antes de registrar qualquer habilidade.
local firstOK,firstErr=pcall(drawUI)
if not firstOK and backend=="Drawing" then
    warnHTB("Drawing incompleto: "..tostring(firstErr))
    for a in pairs(state.objects) do drawingRemove(a.obj) end
    state.objects={}; pools={ui={},overlay={}}; used={ui=0,overlay=0}
    if usePlayerGui() then firstOK,firstErr=pcall(drawUI) end
end
if not firstOK then warnHTB(firstErr); error("HTB interface: "..tostring(firstErr),0) end

-- INPUT V4: Drawing nao tem eventos de botao. Um plano transparente
-- de GuiButtons nativos e opcional; UIS continua funcionando sem ele.
-- A geometria so muda quando a interface muda, nunca durante um gesto.
local function repaint()
    if not state.alive then return end
    local oldHits=hitboxes
    local ok,err=pcall(drawUI)
    if not ok then hitboxes=oldHits; warnHTB(err); return end
    dirty=false
    if refreshInput then
        local good,e=pcall(refreshInput)
        if not good then warnHTB(e) end
    end
end
local function pointer(i)
    if not i then return nil end
    local ok,p=pcall(function() return Vector2.new(i.Position.X,i.Position.Y) end)
    if ok then return p end
end
local function mousePos()
    local ok,p=pcall(function() return UserInputService:GetMouseLocation() end)
    if ok then return p end
end
local function findHit(p)
    if not p then return nil end
    for j=#hitboxes,1,-1 do if inside(hitboxes[j],p) then return hitboxes[j],j,p end end
    -- Alguns ambientes reportam coordenadas sem a barra superior.
    local ok,inset=pcall(function() return game:GetService("GuiService"):GetGuiInset() end)
    if ok and inset and inset.Magnitude>0 then
        for _,q in ipairs({p+inset,p-inset}) do
            for j=#hitboxes,1,-1 do if inside(hitboxes[j],q) then return hitboxes[j],j,q end end
        end
    end
end
local recentPos, recentTime=nil,-10
local gesture=nil
local lastFinished=-10
local function dispatch(b,p)
    if not state.alive or not b then return end
    inputCount=inputCount+1
    local ok,err=pcall(b.fn,p)
    if not ok then currentError="Erro no controle"; warnHTB(err) end
    dirty=true; repaint()
end
local function click(b,p)
    if not b or not p then return end
    local now=os.clock()
    if recentPos and now-recentTime<.18 and (recentPos-p).Magnitude<24 then return end
    recentPos=p; recentTime=now
    dispatch(b,p)
end
local function begin(i,p,forced)
    if not state.alive or not p then return end
    if gesture then return end -- TouchStarted e InputBegan podem chegar juntos.
    inputReceived=inputReceived+1; dirty=true
    local b,j,q=findHit(p)
    if forced and hitboxes[forced] then b=hitboxes[forced]; j=forced; q=p end
    if not b then return end
    gesture={input=i,box=b,index=j,start=q,raw=p,kind=b.kind}
    if b.kind=="slider" then
        activeSlider={input=i,fn=b.fn}; dispatch(b,q)
    elseif b.kind=="hold" then
        holdInput=i; dispatch(b,q)
    end
end
local function move(i,p)
    if not gesture or not p then return end
    local g=gesture
    if i~=g.input and not (g.input and g.input.UserInputType==Enum.UserInputType.MouseButton1 and i and i.UserInputType==Enum.UserInputType.MouseMovement) then return end
    if g.kind=="slider" and activeSlider then
        local q=p+(g.start-g.raw)
        local ok,err=pcall(activeSlider.fn,q)
        if not ok then warnHTB(err) end
        dirty=true
    end
end
local function finish(i,p)
    local g=gesture
    if not g then return end
    if i~=g.input and not (i and g.input and i.UserInputType==Enum.UserInputType.MouseButton1 and g.input.UserInputType==Enum.UserInputType.MouseButton1) then return end
    gesture=nil; activeSlider=nil; lastFinished=os.clock()
    local q=p and p+(g.start-g.raw) or g.start
    if g.kind=="hold" then held=false; holdInput=nil; dirty=true; repaint()
    elseif g.kind=="slider" then recentPos=q; recentTime=os.clock(); dirty=true; repaint()
    elseif inside(g.box,q) or (q-g.start).Magnitude<18 then click(g.box,q) end
end
local function tap(p,forced)
    if not p or not state.alive then return end
    if os.clock()-lastFinished<.18 then return end
    inputReceived=inputReceived+1; dirty=true
    local b,_,q=findHit(p)
    if forced and hitboxes[forced] then b=hitboxes[forced]; q=p end
    if not b then return end
    -- Se o ambiente envia apenas TouchTap, finaliza o gesto pendente.
    if gesture and gesture.kind~="hold" then finish(gesture.input,p); return end
    if b.kind~="hold" then click(b,q) end
end
local function isPointer(i)
    return i.UserInputType==Enum.UserInputType.Touch or i.UserInputType==Enum.UserInputType.MouseButton1
end
local function posFor(i)
    if i.UserInputType==Enum.UserInputType.MouseButton1 or i.UserInputType==Enum.UserInputType.MouseMovement then return mousePos() or pointer(i) end
    return pointer(i)
end
optionalConnect(UserInputService,"InputBegan",function(i,processed)
    if not state.alive then return end
    if i.KeyCode==Enum.KeyCode.RightShift then opened=not opened; held=false; gesture=nil; activeSlider=nil; repaint(); return end
    if i.UserInputType==Enum.UserInputType.MouseButton2 and not opened then held=true; holdInput=i; dirty=true; return end
    if isPointer(i) then begin(i,posFor(i)) end
end)
optionalConnect(UserInputService,"InputChanged",function(i) move(i,posFor(i)) end)
optionalConnect(UserInputService,"InputEnded",function(i)
    if i==holdInput or i.UserInputType==Enum.UserInputType.MouseButton2 then held=false; holdInput=nil; dirty=true end
    if isPointer(i) then finish(i,posFor(i)) end
end)
optionalConnect(UserInputService,"TouchStarted",function(i) begin(i,pointer(i)) end)
optionalConnect(UserInputService,"TouchMoved",function(i) move(i,pointer(i)) end)
optionalConnect(UserInputService,"TouchEnded",function(i) finish(i,pointer(i)) end)
optionalConnect(UserInputService,"TouchTap",function(points) if points and points[1] then tap(points[1]) end end)

-- GuiButtons transparentes para receber Activated e eventos de toque nativos.
-- Se PlayerGui estiver bloqueado, apenas o caminho UIS fica ativo.
local okLayer,layerErr=pcall(function()
    local pg=LocalPlayer:FindFirstChildOfClass("PlayerGui")
    assert(pg,"PlayerGui indisponivel")
    inputLayer=Instance.new("ScreenGui")
    inputLayer.Name="HTB_Core_v4_Input"; inputLayer.IgnoreGuiInset=true
    inputLayer.ResetOnSpawn=false; inputLayer.DisplayOrder=110
    pcall(function() inputLayer.ScreenInsets=Enum.ScreenInsets.None end)
    inputLayer.Parent=pg
end)
if okLayer then
    inputMode="NATIVE + TOUCH"
    refreshInput=function()
        for j,b in ipairs(hitboxes) do
            local btn=inputButtons[j]
            if not btn then
                local ix=j
                btn=Instance.new("TextButton"); btn.Name="Control"..j
                btn.Text=""; btn.BackgroundTransparency=1; btn.BorderSizePixel=0
                btn.AutoButtonColor=false; btn.Active=true; btn.Selectable=false
                btn.ZIndex=2; btn.Parent=inputLayer; inputButtons[j]=btn
                optionalConnect(btn,"InputBegan",function(i) if isPointer(i) then begin(i,posFor(i),ix) end end)
                optionalConnect(btn,"InputChanged",function(i) move(i,posFor(i)) end)
                optionalConnect(btn,"InputEnded",function(i) if isPointer(i) then finish(i,posFor(i)) end end)
                optionalConnect(btn,"Activated",function(i)
                    local h=hitboxes[ix]; if not h or h.kind=="hold" then return end
                    local p=i and posFor(i)
                    if not p or not inside(h,p) then p=Vector2.new(h.x+h.w/2,h.y+h.h/2) end
                    tap(p,ix)
                end)
            end
            btn.Position=UDim2.fromOffset(b.x,b.y); btn.Size=UDim2.fromOffset(b.w,b.h); btn.Visible=true
        end
        for j=#hitboxes+1,#inputButtons do inputButtons[j].Visible=false end
    end
else
    if inputLayer then pcall(function() inputLayer:Destroy() end); inputLayer=nil end
    warnHTB("Entrada nativa indisponivel: "..tostring(layerErr))
end
repaint()

local function living(p)
    if p==LocalPlayer or p:GetAttribute("HTBParticipant")==false then return end
    local ch=p.Character; if not ch then return end
    local h=ch:FindFirstChildOfClass("Humanoid"); local root=ch:FindFirstChild("HumanoidRootPart")
    local head=ch:FindFirstChild("Head") or root
    if h and h.Health>0 and root and head then return ch,h,root,head end
end
local function teammate(p) return LocalPlayer.Team~=nil and p.Team==LocalPlayer.Team end
local function playing()
    local ch=LocalPlayer.Character; local h=ch and ch:FindFirstChildOfClass("Humanoid")
    return LocalPlayer:GetAttribute("HTBParticipant")~=false and h and h.Health>0
end
local function clearView(cam,ch,part)
    local params=RaycastParams.new(); params.FilterType=Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances=LocalPlayer.Character and {LocalPlayer.Character} or {}
    local origin=cam.CFrame.Position; local result=workspace:Raycast(origin,part.Position-origin,params)
    return not result or result.Instance:IsDescendantOf(ch)
end
local function fov(cam) return math.min(cfg.fov,math.min(cam.ViewportSize.X,cam.ViewportSize.Y)*.46) end
local function precision(dt)
    local cam=workspace.CurrentCamera
    if not cfg.precision or not cam or opened or not playing() then return end
    local center=cam.ViewportSize*.5; local radius=fov(cam)
    if cfg.circle then circle("overlay",center.X,center.Y,radius,C.text,5,.65) end
    if cfg.hold and not held then return end
    local target,best=nil,radius
    for _,p in ipairs(Players:GetPlayers()) do
        if not (cfg.team and teammate(p)) then
            local ch,h,root,head=living(p)
            if head then
                local s,on=cam:WorldToViewportPoint(head.Position)
                if on and s.Z>0 then
                    local d=(Vector2.new(s.X,s.Y)-center).Magnitude
                    if d<best and (not cfg.visible or clearView(cam,ch,head)) then target=head; best=d end
                end
            end
        end
    end
    if target and (target.Position-cam.CFrame.Position).Magnitude>.01 then
        local goal=CFrame.new(cam.CFrame.Position,target.Position)
        local response=3+(1-cfg.smooth/100)*30
        cam.CFrame=cam.CFrame:Lerp(goal,cfg.smooth==0 and 1 or 1-math.exp(-response*math.min(dt,.1)))
    end
end
local function phantom()
    local cam=workspace.CurrentCamera
    if not cfg.phantom or not cam or opened or not playing() then return end
    for _,p in ipairs(Players:GetPlayers()) do
        local ch,h,root,head=living(p)
        if head then
            local dist=(root.Position-cam.CFrame.Position).Magnitude
            if dist<=cfg.range and (cfg.walls or clearView(cam,ch,head)) then
                local top,on=cam:WorldToViewportPoint(head.Position+Vector3.new(0,.65,0))
                local bottom=cam:WorldToViewportPoint(root.Position-Vector3.new(0,2.6,0))
                if on and top.Z>0 and bottom.Z>0 then
                    local height=math.max(12,math.abs(bottom.Y-top.Y)); local width=height*.55
                    local x=(top.X+bottom.X)/2-width/2; local y=math.min(top.Y,bottom.Y)
                    local color=teammate(p) and C.blue or C.red
                    if cfg.outline then rect("overlay",x,y,width,height,color,3,false,.95) end
                    if cfg.names then textAt("overlay",p.DisplayName,x-60,y-19,width+120,17,12,C.text,4,true) end
                    if cfg.distance then textAt("overlay",math.floor(dist).." st",x-50,y+height+2,width+100,16,11,C.text,4,true) end
                    if cfg.health then
                        local fraction=clamp(h.Health/math.max(h.MaxHealth,1),0,1)
                        rect("overlay",x-6,y,3,height,C.line,3,true,.85)
                        rect("overlay",x-6,y+height*(1-fraction),3,height*fraction,C.green,4,true,1)
                    end
                end
            end
        end
    end
end
local function velocity()
    if not cfg.velocity or not playing() then resetMovement(); return end
    local h=LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
    if baseMovement and baseMovement.h~=h then resetMovement() end
    if not baseMovement then baseMovement={h=h,speed=h.WalkSpeed,power=h.JumpPower,height=h.JumpHeight} end
    local m=baseMovement
    -- Nao contorna correcoes do servidor: so aplica ao ativar ou alterar valor.
    if m.appliedSpeed~=cfg.speed then h.WalkSpeed=cfg.speed; m.appliedSpeed=cfg.speed end
    if cfg.jump then
        if m.appliedPower~=cfg.power then
            h.JumpPower=cfg.power; m.appliedPower=cfg.power
            m.appliedHeight=cfg.power^2/(2*math.max(workspace.Gravity,1)); h.JumpHeight=m.appliedHeight
        end
    elseif m.appliedPower then
        if h.JumpPower==m.appliedPower then h.JumpPower=m.power end
        if h.JumpHeight==m.appliedHeight then h.JumpHeight=m.height end
        m.appliedPower=nil; m.appliedHeight=nil
    end
end
local errorTimes={}
local function guarded(name,fn,...)
    local ok,err=pcall(fn,...)
    if not ok then
        local message=name..": erro (veja console)"
        if currentError~=message then currentError=message; dirty=true end
        local now=os.clock()
        if not errorTimes[name] or now-errorTimes[name]>5 then warnHTB(name..": "..tostring(err)); errorTimes[name]=now end
    end
end
function state.stop()
    if not state.alive then return end; state.alive=false; held=false; activeSlider=nil
    resetMovement()
    for _,c in ipairs(state.connections) do pcall(function() c:Disconnect() end) end
    for a in pairs(state.objects) do
        if backend=="Drawing" then drawingRemove(a.obj) else pcall(function() a.obj:Destroy() end) end
    end
    if gui then pcall(function() gui:Destroy() end) end
    if inputLayer then pcall(function() inputLayer:Destroy() end) end
    if _G.HTB_Core_v4==state then _G.HTB_Core_v4=nil end
end
local uiClock=0; local moveClock=0
local prevView=nil
connect(RunService.RenderStepped,function(dt)
    if not state.alive then return end
    used.overlay=0
    guarded("Precision",precision,tonumber(dt) or 1/60); guarded("Phantom",phantom); guarded("Overlay",hideUnused,"overlay")
    uiClock=uiClock+(tonumber(dt) or 1/60)
    if uiClock>=1/30 then
        uiClock=0
        local view=viewport()
        if not prevView or view~=prevView then prevView=view; dirty=true end
        if dirty then guarded("Interface",repaint) end
    end
end)
connect(RunService.Heartbeat,function(dt)
    if not state.alive then return end
    moveClock=moveClock+(tonumber(dt) or 1/60)
    if moveClock>=.12 then moveClock=0; guarded("Velocity",velocity) end
end)
connect(LocalPlayer.CharacterRemoving,function() held=false; resetMovement() end)
print("[HTB Core] Pronto / "..backend.." / toque em HTB para reabrir")

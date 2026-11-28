-- Rasterize the emitted rectangles back onto the final surveyed 1/32 m faces.
-- Buried extensions are permitted only between two solids. Every original
-- exposed face must be covered exactly once with its original swatch and normal.
return function(record)
    local dims={record.nx,record.ny,record.nz}
    local stride={1,record.nx,record.nx*record.ny}
    local cells=record.volume.grid.cells
    local seen={}
    local coords={"x","y","z"}
    local vertices=record.vertices
    for i=1,#vertices,6 do
        local a,b,c=vertices[i][1],vertices[i+1][1],vertices[i+2][1]
        local normal,color=vertices[i][2],vertices[i][3]
        local axis=normal.x~=0 and 1 or normal.y~=0 and 2 or 3
        local sign=normal[coords[axis]]
        local u,v=axis%3+1,(axis+1)%3+1
        local z=a[coords[axis]]/record.size-(sign>0 and 1 or 0)
        local slot=math.floor(color.r*255+.5)
        local planeKey=2*axis+(sign>0 and 1 or 0)
        seen[planeKey]=seen[planeKey] or {}
        local faces=seen[planeKey]
        local loU,hiU,loV,hiV=math.huge,-math.huge,math.huge,-math.huge
        for k=i,i+5 do
            local p,n,t=table.unpack(vertices[k])
            assert(n==normal and t==color and p[coords[axis]]==a[coords[axis]])
            local x,y=p[coords[u]]/record.size,p[coords[v]]/record.size
            assert(x%1==0 and y%1==0)
            loU,hiU,loV,hiV=math.min(loU,x),math.max(hiU,x),math.min(loV,y),math.max(hiV,y)
        end
        local area=(hiU-loU)*(hiV-loV)*record.size^2
        local function orientedArea(p,q,r)
            return (q-p):CrossProduct(r-p)[coords[axis]]*sign
        end
        assert(area>0 and orientedArea(a,b,c)==area)
        assert(vertices[i+3][1]==a and vertices[i+4][1]==c and orientedArea(a,c,vertices[i+5][1])==area)
        for y=loV,hiV-1 do for x=loU,hiU-1 do
            assert(z>=0 and z<dims[axis] and x>=0 and x<dims[u] and y>=0 and y<dims[v])
            local address=1+z*stride[axis]+x*stride[u]+y*stride[v]
            assert(cells[address],"rectangle spans a hole")
            if z+sign<0 or z+sign>=dims[axis] or not cells[address+sign*stride[axis]] then
                assert(cells[address]==slot and not faces[address],"overlap or incorrect material")
                faces[address]=true
            end
        end end
    end
    for address in pairs(cells) do
        for axis=1,3 do
            local z=((address-1)//stride[axis])%dims[axis]
            for _,sign in ipairs({-1,1}) do
                if z+sign<0 or z+sign>=dims[axis] or not cells[address+sign*stride[axis]] then
                    assert(seen[2*axis+(sign>0 and 1 or 0)][address],"missing sash face")
                end
            end
        end
    end
end

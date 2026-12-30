These thoughts are in no particular order
1. Still seeing some stuttering during the simulation runs will need further game loop optimizations. we will do that as a targeted session after adjusting a few other things

2. We need to start focusing on the modularity and making sure calculations are happening in the correct place. For Example, the SLAM module on the main computer should be building out the map, the camera, lidar, and mmWave modules are providing the data to the slam module. When we design a module as a catalog item we should be able to flag it as a SLAM capabable sensor and then use something like the module ID so the central SLAM module knows how to use the information it is getting. Maybe there will be a way to store instruction sets with the modules so they can autoload when plugged in? 

3. Houses need some work walls splitting windows etc.

4. Need to start thinking about more realistic textures but that can come later. 

5. Other people are starting to test this for me, need to actually start compiling the game and releassing nightly builds they can download. Preferably the simulation itself can check for updates and tell them when they start it up. This also means I need to get on the UI redesign. 

6. The A* routing seems to forget that the drone can move up and down also. During Auto  Recon outside of going up or down stairs, the drone just stays at one elevation and moves around objects, but really it could raise it's self up and travel around a car

7. We need a feedback and bug report method for alpha/beta testers

8. we also need to design "hardpoints" where things will be mounted and need to start taking practical limits into account for the number of sensors that can actually be attached

9. I want to change the name of the drone shop to the workbench. That fits better with what it ultimately is intended to be

10. I want to be able to design sensor modules in the application (Within reason, not talking about wire traces), so we need a way to set size, determine what the sensor does, define specs etc. it would also be awesome if we could have an MCP server so I could drop you a datasheet and you could design a module in the actual simulation instead of us having to build and manage the catalog in the raw versions. for instance, we designed the mmWave radar module, but it doesn't actually map to the antanna array I am thinking about using. 

11. On that note, I would also like to do some simple cad work to design frames also, and run structural tests simulations etc. 

12. We will need a way for people to define motors and prop configurations 

13. I am kinda mind vomiting right now, so take these new ideas, lets update the TODO and then we should actually try to build a roadmap and identify blockers and things like that. 
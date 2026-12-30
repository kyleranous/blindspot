These thoughts are in no particular order
1. Still seeing some stuttering during the simulation runs will need further game loop optimizations. we will do that as a targeted session after adjusting a few other things

2. We need to start focusing on the modularity and making sure calculations are happening in the correct place. For Example, the SLAM module on the main computer should be building out the map, the camera, lidar, and mmWave modules are providing the data to the slam module. When we design a module as a catalog item we should be able to flag it as a SLAM capabable sensor and then use something like the module ID so the central SLAM module knows how to use the information it is getting. Maybe there will be a way to store instruction sets with the modules so they can autoload when plugged in? 

3. Houses need some work walls splitting windows etc.

4. Need to start thinking about more realistic textures but that can come later. 

5. Other people are starting to test this for me, need to actually start compiling the game and releassing nightly builds they can download. Preferably the simulation itself can check for updates and tell them when they start it up. This also means I need to get on the UI redesign. 

6. The A* routing seems to forget that the drone can move up and down also. During Auto  Recon outside of going up or down stairs, the drone just stays at one elevation and moves around objects, but really it could raise it's self up and travel around a car

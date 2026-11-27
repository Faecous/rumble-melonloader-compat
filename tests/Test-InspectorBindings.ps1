#requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$GameRoot, [string]$Bindings)
$ErrorActionPreference = 'Stop'
if (!$Bindings) { $Bindings = Join-Path $GameRoot 'MelonLoader/Il2CppAssemblies' }
Add-Type -Path (Join-Path $GameRoot 'MelonLoader/net6/Mono.Cecil.dll')

$unity = Join-Path $GameRoot 'MelonLoader/Dependencies/Il2CppAssemblyGenerator/UnityDependencies'
$physics = [Mono.Cecil.ModuleDefinition]::ReadModule((Join-Path $Bindings 'UnityEngine.PhysicsModule.dll'))
$audio = [Mono.Cecil.ModuleDefinition]::ReadModule((Join-Path $Bindings 'UnityEngine.AudioModule.dll'))
$reference = [Mono.Cecil.ModuleDefinition]::ReadModule((Join-Path $unity 'UnityEngine.PhysicsModule.dll'))
try {
    $rigidbody = $physics.GetType('UnityEngine.Rigidbody')
    $freeze = ($rigidbody.Properties | Where-Object Name -eq 'freezeRotation').GetMethod
    $managedCall = @($freeze.Body.Instructions | Where-Object {
        $_.Operand -is [Mono.Cecil.MethodReference] -and $_.Operand.FullName -ceq 'System.Boolean System.Enum::HasFlag(System.Enum)'
    })
    if ($managedCall.Count -ne 1) { throw 'Rigidbody.freezeRotation is missing its managed flag test.' }

    $geometryName = 'UnityEngine.LowLevelPhysics.GeometryHolder'
    $original = $reference.GetType($geometryName)
    $generated = $physics.GetType($geometryName)
    $originalField = $original.Fields | Where-Object Name -ceq 'm_Data'
    $outputField = $generated.Fields | Where-Object Name -ceq 'm_Data'
    $sourceBuffer = $original.NestedTypes | Where-Object FullName -ceq $originalField.FieldType.FullName
    $outputBuffer = $generated.NestedTypes | Where-Object FullName -ceq $outputField.FieldType.FullName
    if (!$sourceBuffer -or !$outputBuffer -or $sourceBuffer.ClassSize -le 0 -or
        $sourceBuffer.ClassSize -ne $outputBuffer.ClassSize -or $sourceBuffer.PackingSize -ne $outputBuffer.PackingSize -or
        $sourceBuffer.Fields[0].FieldType.FullName -cne $outputBuffer.Fields[0].FieldType.FullName) {
        throw 'Collider.GeometryHolder does not match the fixed buffer in the Unity reference.'
    }

    $source = $audio.GetType('UnityEngine.AudioSource')
    $container = $source.Methods | Where-Object Name -ceq 'get_containerActivePlayables_Injected'
    $guard = $container.Body.Instructions
    if (!($guard | Where-Object { $_.OpCode.Name -eq 'ldstr' -and $_.Operand -like '*UnityEngine.ActivePlayable*' }) -or
        !($guard | Where-Object { $_.OpCode.Name -eq 'throw' }) -or ($guard | Where-Object { $_.OpCode.Name -in 'call','callvirt','calli' })) {
        throw 'Expected a named managed diagnostic for the missing native audio array element on this game build.'
    }
    foreach ($name in 'minVolume','maxVolume') {
        $getter = ($source.Properties | Where-Object Name -ceq $name).GetMethod
        $log = $getter.Body.Instructions | Where-Object { $_.Operand -is [Mono.Cecil.MethodReference] -and $_.Operand.FullName -ceq 'System.Void UnityEngine.Debug::LogError(Il2CppSystem.Object)' }
        if (!$log -or $log.Previous.Operand.FullName -cne 'Il2CppSystem.Object Il2CppSystem.Object::op_Implicit(System.String)') {
            throw "AudioSource.$name cannot pass its deprecation message to Unity."
        }
    }
    Write-Output "Verified Rigidbody flag checks, the $($outputBuffer.ClassSize)-byte collider buffer and audio diagnostics."
} finally {
    $reference.Dispose()
    $audio.Dispose()
    $physics.Dispose()
}

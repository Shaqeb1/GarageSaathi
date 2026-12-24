import 'package:material_ui/material_ui.dart';
import '../../core/format/indian_format.dart';
import '../../data/api_client.dart';

/// Edits customer or vehicle profile fields using the profile revision returned
/// by the directory endpoint. Registration stays fixed; ownership has a separate reviewed workflow.
class ProfileEditDialog extends StatefulWidget {
  const ProfileEditDialog({super.key, required this.client, required this.profile, required this.shopId, required this.vehicle, required this.ownerAdmin});
  final ClassicApiClient client;
  final Map<String, dynamic> profile;
  final String shopId;
  final bool vehicle;
  final bool ownerAdmin;
  @override State<ProfileEditDialog> createState() => _ProfileEditDialogState();
}

class _ProfileEditDialogState extends State<ProfileEditDialog> {
  late final _name = TextEditingController(text: widget.profile[widget.vehicle ? 'makeModel' : 'name']?.toString() ?? '');
  late final _segment = ValueNotifier<String>((widget.profile['segment'] ?? 'HATCHBACK').toString());
  late final _fuel = ValueNotifier<String>((widget.profile['fuelType'] ?? 'PETROL').toString());
  late final _transmission = ValueNotifier<String>((widget.profile['transmission'] ?? 'MANUAL').toString());
  late final _odometer = TextEditingController(text: widget.profile['lastOdometerKm']?.toString() ?? '');
  late final _odometerReason = TextEditingController();
  bool _saving = false, _uncertain = false;
  String? _error;
  String? _key;
  Map<String, Object?>? _pendingBody;
  @override void dispose(){_name.dispose();_odometer.dispose();_odometerReason.dispose();_segment.dispose();_fuel.dispose();_transmission.dispose();super.dispose();}

  Future<void> _save() async {
    if (_saving) return;
    final id=widget.profile['id']; final revision=widget.profile['profileRevision'] ?? widget.profile['revision'];
    if(id is! String || revision is! num){setState(()=>_error='Reload this profile before editing.');return;}
    if (_pendingBody == null) {
      final body=<String,Object?>{'shopId':widget.shopId,'expectedRevision':revision.toInt()};
      if(widget.vehicle){final km=_odometer.text.trim().isEmpty?null:int.tryParse(_odometer.text.trim());if(_odometer.text.trim().isNotEmpty&&(km==null||km<0||km>2000000)){setState(()=>_error='Enter a valid odometer reading.');return;}body.addAll({'makeModel':_name.text.trim(),'segment':_segment.value,'fuelType':_fuel.value,'transmission':_transmission.value,'lastOdometerKm':km});final oldKm=(widget.profile['lastOdometerKm'] as num?)?.toInt();if(km!=oldKm){final reason=_odometerReason.text.trim();if(reason.length<5){setState(()=>_error='Explain the odometer correction (at least 5 characters).');return;}body['odometerCorrectionReason']=reason;}}
      else {
        body['name']=_name.text.trim();
      }
      if(_name.text.trim().isEmpty){setState(()=>_error='This field is required.');return;}
      _pendingBody=Map<String,Object?>.unmodifiable(body);
    }
    _key ??= newOperationKey(); setState(()=>_saving=true);
    try{await widget.client.writeStaff('${widget.vehicle?'vehicles':'customers'}/$id/profile',body:_pendingBody!,idempotencyKey:_key!);if(mounted)Navigator.pop(context,true);}
    on ApiException catch(e){if(mounted)setState((){_error=e.message;_uncertain=e.isNetworkError||e.statusCode==0||e.statusCode>=500;if(!_uncertain){_key=null;_pendingBody=null;}});}
    catch(_){if(mounted)setState((){_error='The save result is unknown. Retry with the same request and request key.';_uncertain=true;});}
    finally{if(mounted)setState(()=>_saving=false);}
  }

  @override Widget build(BuildContext context)=>PopScope(canPop:!_saving&&!_uncertain,child:AlertDialog(title:Text(widget.vehicle?'Edit vehicle':'Edit customer'),content:SizedBox(width:420,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[if(!widget.ownerAdmin)const Text('Only an owner admin can edit shared customer or vehicle identity details.'),if(widget.ownerAdmin)TextField(enabled:!_saving&&!_uncertain,controller:_name,decoration:InputDecoration(labelText:widget.vehicle?'Make and model':'Customer name')),...widget.vehicle&&widget.ownerAdmin?[
    ValueListenableBuilder<String>(valueListenable:_segment,builder:(c,v,_)=>DropdownButtonFormField<String>(initialValue:v,isExpanded:true,itemHeight:null,decoration:const InputDecoration(labelText:'Vehicle type'),items:vehicleTypes.entries.map((type)=>DropdownMenuItem(value:type.key,child:Text(type.value))).toList(),onChanged:_saving||_uncertain?null:(x){if(x!=null)_segment.value=x;},)),
    ValueListenableBuilder<String>(valueListenable:_fuel,builder:(c,v,_)=>DropdownButtonFormField<String>(initialValue:v,decoration:const InputDecoration(labelText:'Fuel'),items:const ['PETROL','DIESEL','CNG','HYBRID','EV'].map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:_saving||_uncertain?null:(x){if(x!=null)_fuel.value=x;},)),
    ValueListenableBuilder<String>(valueListenable:_transmission,builder:(c,v,_)=>DropdownButtonFormField<String>(initialValue:v,decoration:const InputDecoration(labelText:'Transmission'),items:const ['MANUAL','AUTOMATIC'].map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:_saving||_uncertain?null:(x){if(x!=null)_transmission.value=x;},)),
    TextField(enabled:!_saving&&!_uncertain,controller:_odometer,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Last odometer (km)',hintText:'Leave blank to clear')),
    const SizedBox(height:8),
    TextField(enabled:!_saving&&!_uncertain,controller:_odometerReason,maxLines:2,decoration:const InputDecoration(labelText:'Reason for odometer correction',helperText:'Required when changing this profile value. Visit readings remain unchanged.')),
  ]:[],if(_error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)))]))),actions:[TextButton(onPressed:_saving||_uncertain?null:()=>Navigator.pop(context,false),child:const Text('Cancel')),if(widget.ownerAdmin)FilledButton(onPressed:_saving?null:_save,child:_saving?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Text('Save'))]));
}
